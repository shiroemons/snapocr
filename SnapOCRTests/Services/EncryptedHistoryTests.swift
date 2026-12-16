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

private enum UnboundHistory {
    @Model
    final class CaptureRecord {
        @Attribute(originalName: "text") private var legacyText: String = ""
        var ciphertext: Data?
        var timestamp: Date
        var recognizedLanguages: [String]

        init(ciphertext: Data?) {
            self.ciphertext = ciphertext
            timestamp = .now
            recognizedLanguages = ["ja"]
        }
    }
}

@Suite("Encrypted history")
@MainActor
struct EncryptedHistoryTests {
    private let key = SymmetricKey(size: .bits256)

    @Test func keyIsGeneratedOnceAndReused() throws {
        var stored: Data?
        let created = try HistoryKey(
            read: { _, _ in errSecItemNotFound },
            add: { attributes, _ in
                let item = attributes as? [String: Any]
                stored = item?[kSecValueData as String] as? Data
                return errSecSuccess
            }
        ).load(allowCreation: true)
        #expect(stored?.count == 32)
        let original = try #require(stored)
        let restored = try HistoryKey(
            read: { _, result in
                result?.pointee = original as CFData
                return errSecSuccess
            },
            add: { _, _ in errSecDuplicateItem }
        ).load(allowCreation: false)
        #expect(created == restored)
    }

    @Test func missingDeniedAndMalformedKeysNeverTriggerReplacement() {
        for status in [errSecItemNotFound, errSecAuthFailed, errSecSuccess] {
            var attemptedWrite = false
            #expect(throws: HistoryKey.Failure.self) {
                try HistoryKey(
                    read: { _, result in
                        result?.pointee = Data([0]) as CFData
                        return status
                    },
                    add: { _, _ in
                        attemptedWrite = true
                        return errSecSuccess
                    }
                ).load(allowCreation: status != errSecItemNotFound)
            }
            #expect(!attemptedWrite)
        }
        #expect(throws: HistoryKey.Failure.self) {
            try HistoryKey(
                read: { _, _ in errSecItemNotFound }, add: { _, _ in errSecAuthFailed }
            ).load(allowCreation: true)
        }
    }

    func makeStoreURL() throws -> URL {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        return directory.appending(path: "history.store")
    }

    func removeStore(at url: URL) {
        do {
            try FileManager.default.removeItem(at: url.deletingLastPathComponent())
        } catch {
            Issue.record("テスト用ストアの削除に失敗: \(error)")
        }
    }

    func withStore(_ body: (URL) throws -> Void) throws {
        let url = try makeStoreURL()
        defer { removeStore(at: url) }
        try body(url)
    }

    func open(_ url: URL) throws -> ModelContainer {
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
                context.insert(LegacyHistory.CaptureRecord(
                    text: "sensitive-data-123456", timestamp: date.addingTimeInterval(-1), languages: []
                ))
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
                try checkStoreFiles(at: url)
                history.addRecord(text: "New", languages: ["en"])
            }
            let reopened = try HistoryService(modelContainer: open(url)) { create in
                #expect(!create)
                return key
            }
            let match = try #require(reopened.fetchAll(searchText: "test").first)
            #expect(match.timestamp == date)
            #expect(match.recognizedLanguages == ["ja"])
            #expect(reopened.fetchAll().map(\.text) == ["New", "移行 Test", "sensitive-data-123456"])
        }
    }

    @Test func oldCiphertextIsAuthenticatedBeforeMigration() throws {
        try withStore { url in
            let sealed = try AES.GCM.seal(Data("既存の本文".utf8), using: key)
            do {
                let store = try ModelContainer(
                    for: UnboundHistory.CaptureRecord.self, configurations: ModelConfiguration(url: url)
                )
                let context = ModelContext(store)
                context.insert(UnboundHistory.CaptureRecord(ciphertext: sealed.combined))
                try context.save()
            }
            let container = try open(url)
            #expect(throws: CryptoKitError.self) {
                try HistoryService(modelContainer: container) { _ in SymmetricKey(size: .bits256) }
            }
            let history = try HistoryService(modelContainer: container) { _ in key }
            let record = try #require(history.recentRecords.first)
            #expect(record.text == "既存の本文")
            #expect(record.ciphertext != sealed.combined)
            #expect(record.recordID != nil)
            let reopened = try HistoryService(modelContainer: open(url)) { _ in key }
            #expect(reopened.recentRecords.first?.text == "既存の本文")
        }
    }

    @Test func interruptedCompactionResumesWithoutReencrypting() throws {
        try withStore { url in
            #expect(throws: CocoaError.self) { try HistoryService.compactStore(url) }
            let history = try HistoryService(modelContainer: open(url)) { _ in key }
            history.addRecord(text: "記録", languages: [])
            let marker = url.appendingPathExtension("compact")
            try Data().write(to: marker)
            let reopened = try HistoryService(modelContainer: open(url)) { _ in key }
            #expect(!FileManager.default.fileExists(atPath: marker.path))
            #expect(reopened.recentRecords.first?.ciphertext == history.recentRecords.first?.ciphertext)
        }
    }

    @Test func changedMetadataFailsAuthentication() throws {
        try withStore { url in
            let container = try open(url)
            let history = try HistoryService(modelContainer: container) { _ in key }
            let date = Date.now
            for text in ["一件目", "二件目"] {
                history.addRecord(text: text, languages: ["ja", "en"], timestamp: date)
            }
            let context = ModelContext(container)
            let records = try context.fetch(FetchDescriptor<CaptureRecord>())
            let record = try #require(records.first)
            #expect(record.recordID != records.last?.recordID)
            let swapped = try #require(records.last?.ciphertext)
            #expect(throws: CryptoKitError.self) { try record.decrypt(swapped, using: key) }
            record.timestamp.addTimeInterval(1)
            #expect(throws: CryptoKitError.self) { try record.unlock(using: key) }
            record.timestamp = date
            record.recognizedLanguages = ["jaen"]
            try context.save()
            #expect(throws: CryptoKitError.self) { try HistoryService(modelContainer: container) { _ in key } }
            #expect(record.text.isEmpty)
        }
    }

    @Test func trimmingAndDeletingEncryptedRecordsSurviveReopening() throws {
        try withStore { url in
            do {
                let history = try HistoryService(modelContainer: open(url)) { _ in key }
                for index in 1...8 {
                    history.addRecord(
                        text: "履歴 \(index)", languages: ["ja"],
                        timestamp: Date(timeIntervalSince1970: Double(index)), maxCount: 6
                    )
                }
                let selected = history.fetchAll().filter { ["履歴 3", "履歴 6"].contains($0.text) }
                history.delete(ids: Set(selected.map(\.persistentModelID)))
            }
            do {
                let reopened = try HistoryService(modelContainer: open(url)) { _ in key }
                #expect(reopened.fetchAll().map(\.text) == ["履歴 8", "履歴 7", "履歴 5", "履歴 4"])
                #expect(reopened.recentRecords.count == 4)
                reopened.deleteAll()
            }
            let cleared = try HistoryService(modelContainer: open(url)) { _ in key }
            #expect(cleared.recordCount() == 0)
            #expect(cleared.recentRecords.isEmpty)
        }
    }

    @Test func incompleteRecordDoesNotOverwriteEncryptedHistory() throws {
        try withStore { url in
            let container = try open(url)
            let history = try HistoryService(modelContainer: container) { _ in key }
            history.addRecord(text: "保存済み", languages: ["ja"])
            let context = ModelContext(container)
            let incomplete = CaptureRecord(text: "未暗号化")
            context.insert(incomplete)
            try context.save()
            #expect(throws: CocoaError.self) {
                try HistoryService(modelContainer: container) { _ in key }
            }
            let records = try ModelContext(container).fetch(FetchDescriptor<CaptureRecord>())
            #expect(records.count == 2)
            #expect(records.filter { $0.ciphertext == nil }.count == 1)
            context.delete(incomplete)
            try context.save()
            let recovered = try HistoryService(modelContainer: open(url)) { _ in key }
            #expect(recovered.fetchAll().map(\.text) == ["保存済み"])
        }
    }

    @Test func encryptionFailureNeverSavesPlaintext() throws {
        try withStore { url in
            let container = try open(url)
            let history = try HistoryService(modelContainer: container) { _ in SymmetricKey(data: Data([0])) }
            history.addRecord(text: "保存しない本文", languages: ["ja"])
            #expect(history.recentRecords.isEmpty)
            #expect(try ModelContext(container).fetchCount(FetchDescriptor<CaptureRecord>()) == 0)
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
            #expect(!bytes.contains(Data("sensitive-data-123456".utf8)), "\(file.lastPathComponent)")
        }
    }
}
