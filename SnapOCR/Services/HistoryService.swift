//
//  HistoryService.swift
//  SnapOCR
//

import CryptoKit
import Foundation
import Observation
import os
import SQLite3
import SwiftData

@MainActor
protocol HistoryContext: AnyObject {
    func fetch<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) throws -> [T]
    func fetchCount<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) throws -> Int
    func insert<T: PersistentModel>(_ model: T)
    func delete<T: PersistentModel>(_ model: T)
    func save() throws
    func rollback()
}

extension ModelContext: HistoryContext {}

/// OCR履歴のCRUD操作を提供するサービス。
/// SwiftDataのModelContextを使用してCaptureRecordを永続化する。
@Observable
@MainActor
final class HistoryService {
    private static let logger = Logger(category: "HistoryService")
    static let recentRecordsLimit = 5

    /// Retained to prevent deallocation; ModelContext does not strongly reference its container.
    private let modelContainer: ModelContainer
    private let modelContext: any HistoryContext
    private let keyStore: HistoryKey
    @ObservationIgnored private var key: SymmetricKey
    private var generation: String?
    let isPersistent: Bool
    var deviceBound: Bool { generation?.hasPrefix("device-") == true }
    private static let sessionKey = SymmetricKey(size: .bits256)

    private(set) var recentRecords: [CaptureRecord] = []

    convenience init(configuration: ModelConfiguration) throws {
        try self.init(modelContainer: ModelContainer(for: CaptureRecord.self, configurations: configuration))
    }

    init(
        modelContainer: ModelContainer,
        keyStore: HistoryKey = HistoryKey(),
        keyProvider: @MainActor (Bool) throws -> SymmetricKey? = { _ in nil },
        makeContext: (ModelContainer) -> any HistoryContext = ModelContext.init
    ) throws {
        self.modelContainer = modelContainer
        self.keyStore = keyStore
        let context = makeContext(modelContainer)
        self.modelContext = context
        var encrypted = Self.newestFirstDescriptor()
        encrypted.predicate = #Predicate { $0.ciphertext != nil }
        encrypted.fetchLimit = 1
        let sample = try context.fetch(encrypted).first
        isPersistent = modelContainer.configurations.contains { !$0.isStoredInMemoryOnly }
        if isPersistent {
            let version = sample == nil ? keyStore.currentGeneration : sample?.keyGeneration
            generation = version
            key = try keyProvider(sample == nil) ?? keyStore.load(allowCreation: sample == nil, generation: version)
        } else {
            key = Self.sessionKey
        }
        try migrateHistory(encrypted: sample != nil)
        recentRecords = try readRecords(limit: Self.recentRecordsLimit)
        // 設定を復元せずストアだけ戻した場合も、履歴を空にした後に保護方式を維持する。
        if let generation, generation != keyStore.currentGeneration {
            keyStore.currentGeneration = generation
        }
    }

    private func migrateHistory(encrypted: Bool) throws {
        let legacy = FetchDescriptor<CaptureRecord>(predicate: #Predicate { record in
            record.recordID == nil || record.ciphertext == nil
        })
        let pending = try modelContext.fetch(legacy)
        let stores = modelContainer.configurations.filter { !$0.isStoredInMemoryOnly }
        // 混在した平文を新規データとして信用しない。旧暗号文も全件を検証してから一括保存する。
        for record in pending {
            guard record.recordID == nil, (record.ciphertext != nil) == encrypted else {
                throw CocoaError(.fileReadCorruptFile)
            }
            if encrypted { try record.unlock(using: key) }
            try record.encrypt(using: key, generation: generation)
        }
        // 保存後に容量不足や中断が起きても次の起動で再試行する。マーカーには本文を含めない。
        if !pending.isEmpty {
            for store in stores { try Data().write(to: store.url.appendingPathExtension("compact"), options: .atomic) }
            try modelContext.save()
        }
        for store in stores {
            let marker = store.url.appendingPathExtension("compact")
            if FileManager.default.fileExists(atPath: marker.path) {
                try Self.compactStore(store.url)
                try FileManager.default.removeItem(at: marker)
            }
        }
    }

    // 旧本文の残る空き領域を再構築し、古いページを含む WAL も切り詰める。
    static func compactStore(_ url: URL) throws {
        var database: OpaquePointer?
        let status = sqlite3_open_v2(url.path, &database, SQLITE_OPEN_READWRITE, nil)
        defer { sqlite3_close(database) }
        guard status == SQLITE_OK,
              sqlite3_exec(database, "VACUUM", nil, nil, nil) == SQLITE_OK,
              sqlite3_wal_checkpoint_v2(database, "main", SQLITE_CHECKPOINT_TRUNCATE, nil, nil) == SQLITE_OK
        else { throw CocoaError(.fileWriteUnknown) }
    }

    func rotateKey(deviceOnly: Bool) throws {
        guard isPersistent else { throw HistoryKey.Failure.invalidKey }
        let next = (deviceOnly ? "device-" : "local-") + UUID().uuidString
        let records = try modelContext.fetch(FetchDescriptor<CaptureRecord>())
        for record in records { try record.unlock(using: key) }
        // 新しい鍵を実際に取り出せることを確認し、保存成功まで旧鍵を有効にしておく。
        let replacement = try keyStore.load(allowCreation: true, generation: next)
        guard try keyStore.load(allowCreation: false, generation: next) == replacement else {
            throw HistoryKey.Failure.invalidKey
        }
        do {
            for record in records { try record.encrypt(using: replacement, generation: next) }
            try modelContext.save()
        } catch {
            modelContext.rollback()
            throw error
        }
        key = replacement
        generation = next
        keyStore.currentGeneration = next
        refreshRecentRecords()
    }

    // MARK: - Create

    func addRecord(
        text: String,
        languages: [String],
        timestamp: Date = .now,
        maxCount: Int? = nil
    ) {
        guard !text.isEmpty else {
            Self.logger.warning("Attempted to add record with empty text")
            return
        }
        let record = CaptureRecord(
            text: text,
            timestamp: timestamp,
            recognizedLanguages: languages
        )
        do {
            try record.encrypt(using: key, generation: generation)
        } catch {
            Self.logger.error("Failed to encrypt history record")
            return
        }
        modelContext.insert(record)
        guard saveContext() else { return }
        if let maxCount {
            removeOverflow(beyond: maxCount)
        }
        refreshRecentRecords()
    }

    // MARK: - Read

    func fetchAll(searchText: String = "") -> [CaptureRecord] {
        // 変更のたびに差し替わる recentRecords を読み、呼び出し元の SwiftUI ビューが履歴の変更で再評価されるようにする
        _ = recentRecords
        do {
            let records = try readRecords()
            guard !searchText.isEmpty else { return records }
            return records.filter { $0.text.localizedStandardContains(searchText) }
        } catch {
            Self.logger.error("Failed to read history: \(error.localizedDescription, privacy: .private)")
            return []
        }
    }

    /// 保存されているレコードの総数。レコード本体を読み込まずに数える。
    func recordCount() -> Int {
        do {
            return try modelContext.fetchCount(FetchDescriptor<CaptureRecord>())
        } catch {
            Self.logger.error("Failed to count records: \(error.localizedDescription)")
            return 0
        }
    }

    // MARK: - Delete

    func delete(_ record: CaptureRecord) {
        modelContext.delete(record)
        saveContext()
        refreshRecentRecords()
    }

    func delete(ids: Set<PersistentIdentifier>) {
        guard !ids.isEmpty else { return }
        // model(for:) は削除済みの ID にも無効なモデルを返し、保存時にプロセスが落ちるので、存在するものだけを取得する
        let targetIDs = Array(ids)
        let descriptor = FetchDescriptor<CaptureRecord>(
            predicate: #Predicate { targetIDs.contains($0.persistentModelID) }
        )
        if deleteMatching(descriptor) { refreshRecentRecords() }
    }

    func deleteAll() {
        if deleteMatching(FetchDescriptor<CaptureRecord>()) { recentRecords = [] }
    }

    // MARK: - Trimming

    func trimToLimit(_ limit: Int) {
        if removeOverflow(beyond: limit) { refreshRecentRecords() }
    }

    // MARK: - Private

    private static func newestFirstDescriptor() -> FetchDescriptor<CaptureRecord> {
        FetchDescriptor<CaptureRecord>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
    }

    @discardableResult
    private func removeOverflow(beyond limit: Int) -> Bool {
        guard limit >= 0 else { return false }
        var descriptor = Self.newestFirstDescriptor()
        descriptor.fetchOffset = limit
        return deleteMatching(descriptor)
    }

    private func deleteMatching(_ descriptor: FetchDescriptor<CaptureRecord>) -> Bool {
        let records: [CaptureRecord]
        do {
            records = try modelContext.fetch(descriptor)
        } catch {
            Self.logger.error("Failed to fetch records to delete: \(error.localizedDescription)")
            return false
        }
        guard !records.isEmpty else { return false }
        // 一括削除だと読み込み済みのモデルが行を失ったまま残るので、コンテキストに削除を把握させる
        for record in records {
            modelContext.delete(record)
        }
        return saveContext()
    }

    private func readRecords(limit: Int? = nil) throws -> [CaptureRecord] {
        var descriptor = Self.newestFirstDescriptor()
        descriptor.fetchLimit = limit
        let records = try modelContext.fetch(descriptor)
        for record in records where record.text.isEmpty {
            try record.unlock(using: key)
        }
        return records
    }

    private func refreshRecentRecords() {
        do {
            recentRecords = try readRecords(limit: Self.recentRecordsLimit)
        } catch {
            Self.logger.error("Failed to refresh recent records: \(error.localizedDescription, privacy: .private)")
            recentRecords = []
        }
    }

    /// 失敗したら未保存の変更を取り消し、画面とディスクの内容がずれないようにする。
    @discardableResult
    private func saveContext() -> Bool {
        do {
            try modelContext.save()
            return true
        } catch {
            Self.logger.error("ModelContext save failed: \(error.localizedDescription)")
            modelContext.rollback()
            return false
        }
    }
}
