import CryptoKit
import Foundation
import Security
@testable import SnapOCR
import SwiftData
import Testing

// 旧版と同じスキーマからの移行を実際の SQLite ファイルで検証する。
private enum LegacyHistory {
    @Model
    final class CaptureRecord {
        var text: String
        var timestamp: Date
        var recognizedLanguages: [String]

        init(text: String, timestamp: Date, languages: [String]) {
            self.text = text
            self.timestamp = timestamp
            recognizedLanguages = languages
        }
    }
}

@Suite("Encrypted history")
@MainActor
struct EncryptedHistoryTests {
    private let key = SymmetricKey(size: .bits256)

    @Test func keyIsGeneratedOnceAndReused() throws {
        var stored: Data?
        let created = try HistoryKey.load(
            allowCreation: true,
            read: { _, _ in errSecItemNotFound },
            add: { attributes, _ in
                let item = attributes as? [String: Any]
                stored = item?[kSecValueData as String] as? Data
                return errSecSuccess
            }
        )
        #expect(stored?.count == 32)
        let original = try #require(stored)
        let restored = try HistoryKey.load(
            allowCreation: false,
            read: { _, result in
                result?.pointee = original as CFData
                return errSecSuccess
            },
            add: { _, _ in errSecDuplicateItem }
        )
        #expect(created == restored)
    }

    @Test func missingDeniedAndMalformedKeysNeverTriggerReplacement() {
        for status in [errSecItemNotFound, errSecAuthFailed, errSecSuccess] {
            var attemptedWrite = false
            #expect(throws: HistoryKey.Failure.self) {
                try HistoryKey.load(
                    allowCreation: status != errSecItemNotFound,
                    read: { _, result in
                        result?.pointee = Data([0]) as CFData
                        return status
                    },
                    add: { _, _ in
                        attemptedWrite = true
                        return errSecSuccess
                    }
                )
            }
            #expect(!attemptedWrite)
        }
        #expect(throws: HistoryKey.Failure.self) {
            try HistoryKey.load(
                allowCreation: true, read: { _, _ in errSecItemNotFound }, add: { _, _ in errSecAuthFailed }
            )
        }
    }

    private func withStore(_ body: (URL) throws -> Void) throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer {
            do {
                try FileManager.default.removeItem(at: directory)
            } catch {
                Issue.record("テスト用ストアの削除に失敗: \(error)")
            }
        }
        try body(directory.appending(path: "history.store"))
    }

    private func open(_ url: URL) throws -> ModelContainer {
        try ModelContainer(for: CaptureRecord.self, configurations: ModelConfiguration(url: url))
    }

    @Test func migrationPreservesTextMetadataAndSearchAfterRestart() throws {
        try withStore { url in
            let date = Date(timeIntervalSince1970: 1_000)
            do {
                let store = try ModelContainer(
                    for: LegacyHistory.CaptureRecord.self, configurations: ModelConfiguration(url: url)
                )
                let context = ModelContext(store)
                context.insert(LegacyHistory.CaptureRecord(text: "移行 Test", timestamp: date, languages: ["ja"]))
                try context.save()
            }
            do {
                let container = try open(url)
                #expect(throws: HistoryKey.Failure.self) {
                    try HistoryService(modelContainer: container) { _ in throw HistoryKey.Failure.invalidKey }
                }
                let history = try HistoryService(modelContainer: container) { create in
                    #expect(create)
                    return key
                }
                #expect(history.recentRecords.first?.text == "移行 Test")
                history.addRecord(text: "New", languages: ["en"])
            }
            let reopened = try HistoryService(modelContainer: open(url)) { create in
                #expect(!create)
                return key
            }
            let match = try #require(reopened.fetchAll(searchText: "test").first)
            #expect(match.timestamp == date)
            #expect(match.recognizedLanguages == ["ja"])
            #expect(reopened.fetchAll().map(\.text) == ["New", "移行 Test"])
        }
    }

    @Test func missingOrWrongKeyCannotReplaceEncryptedHistory() throws {
        try withStore { url in
            let container = try open(url)
            let history = try HistoryService(modelContainer: container) { _ in key }
            for _ in 0..<2 { history.addRecord(text: "sensitive-data-123456", languages: []) }
            let context = ModelContext(container)
            let raw = try context.fetch(FetchDescriptor<CaptureRecord>())
            #expect(raw.count == 2)
            #expect(raw.allSatisfy { $0.text.isEmpty && $0.ciphertext != nil })
            #expect(raw.first?.ciphertext != raw.last?.ciphertext)
            try checkStoreFiles(at: url)
            #expect(throws: HistoryKey.Failure.self) {
                try HistoryService(modelContainer: container) { create in
                    #expect(!create)
                    throw HistoryKey.Failure.invalidKey
                }
            }
            #expect(throws: CryptoKitError.self) {
                try HistoryService(modelContainer: container) { _ in SymmetricKey(size: .bits256) }
            }
            let reopened = try HistoryService(modelContainer: container) { _ in key }
            #expect(reopened.fetchAll().map(\.text) == Array(repeating: "sensitive-data-123456", count: 2))
        }
    }

    private func checkStoreFiles(at url: URL) throws {
        let files = try FileManager.default.contentsOfDirectory(
            at: url.deletingLastPathComponent(), includingPropertiesForKeys: [.isRegularFileKey]
        )
        #expect(files.contains { $0.lastPathComponent == url.lastPathComponent })
        for file in files where try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
            let bytes = try Data(contentsOf: file)
            #expect(!bytes.contains(Data("sensitive-data-123456".utf8)))
        }
    }
}
