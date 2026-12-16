import CryptoKit
import Foundation
import Security
@testable import SnapOCR
import SwiftUI
import Testing

// Secure Enclave のない環境でも同じ HPKE の暗号化と復号を検証する。
nonisolated private struct TestDeviceKey: HistoryDeviceKey {
    let key: P256.KeyAgreement.PrivateKey
    var dataRepresentation: Data { key.rawRepresentation }
    var publicKey: P256.KeyAgreement.PublicKey { key.publicKey }
    func sharedSecretFromKeyAgreement(with publicKeyShare: P256.KeyAgreement.PublicKey) throws -> SharedSecret {
        try key.sharedSecretFromKeyAgreement(with: publicKeyShare)
    }
}

@MainActor
private final class MemoryKeychain {
    var items: [String: Data] = [:]
    var denyNewKeys = false
    var corruptWrites = false
    let defaults = TestUserDefaults.make()

    func store() -> HistoryKey {
        HistoryKey(
            read: { [self] query, result in
                let item = query as? [String: Any]
                guard let name = item?[kSecAttrAccount as String] as? String,
                      let bytes = items[name] else { return errSecItemNotFound }
                result?.pointee = bytes as CFData
                return errSecSuccess
            },
            add: { [self] attributes, _ in
                let item = attributes as? [String: Any]
                guard !denyNewKeys, let name = item?[kSecAttrAccount as String] as? String,
                      let bytes = item?[kSecValueData as String] as? Data else { return errSecAuthFailed }
                items[name] = corruptWrites ? Data(repeating: 0, count: 32) : bytes
                return errSecSuccess
            },
            defaults: defaults,
            generate: { _, _, _ in TestDeviceKey(key: P256.KeyAgreement.PrivateKey()) },
            restore: { bytes, _ in try TestDeviceKey(key: P256.KeyAgreement.PrivateKey(rawRepresentation: bytes)) }
        )
    }
}

extension EncryptedHistoryTests {
    @Test func deviceKeyIsWrappedAndReadBackBeforeUse() throws {
        let chain = MemoryKeychain()
        var store = chain.store()
        if SecureEnclave.isAvailable {
            store.generate = HistoryKey().generate
            store.restore = HistoryKey().restore
        }
        let version = "device-\(UUID().uuidString)"
        let generated = try store.load(allowCreation: true, generation: version)
        let wrapped = try #require(chain.items["AES-GCM.\(version)"])
        #expect(!wrapped.contains(generated.withUnsafeBytes { Data($0) }))
        #expect(try store.load(allowCreation: false, generation: version) == generated)
        chain.items["AES-GCM.device-other"] = wrapped
        #expect(throws: (any Error).self) { try store.load(allowCreation: false, generation: "device-other") }
    }

    @Test func rotationReencryptsRecordsAndPreservesProtectionAfterClearing() throws {
        try withStore { url in
            let chain = MemoryKeychain()
            let store = chain.store()
            let container = try open(url)
            let history = try HistoryService(modelContainer: container, keyStore: store)
            history.addRecord(text: "更新前", languages: ["ja"])
            let original = try #require(history.recentRecords.first?.ciphertext)
            let old = try store.load(allowCreation: false)
            try history.rotateKey(deviceOnly: true)
            #expect(history.deviceBound)
            let record = try #require(history.recentRecords.first)
            #expect(record.ciphertext != original)
            #expect(throws: CryptoKitError.self) { try record.unlock(using: old) }
            let settings = SettingsService(userDefaults: chain.defaults)
            let prefs = HistoryPreferences(settingsService: settings, historyService: history)
            let view = HistorySettingsView(preferences: prefs, onShowHistory: {})
            #expect(NSHostingView(rootView: view).fittingSize.width > 0)
            history.addRecord(text: "更新後", languages: [])
            let reopened = try HistoryService(modelContainer: open(url), keyStore: store)
            #expect(reopened.fetchAll().map(\.text) == ["更新後", "更新前"])
            reopened.deleteAll()
            let empty = try HistoryService(modelContainer: open(url), keyStore: store)
            #expect(empty.deviceBound)
            empty.addRecord(text: "再保存", languages: [])
            try empty.rotateKey(deviceOnly: false)
            let portable = try HistoryService(modelContainer: open(url), keyStore: store)
            #expect(!portable.deviceBound)
            #expect(portable.recentRecords.first?.text == "再保存")
            #expect(chain.items.count == 3)
        }
    }

    @Test func failedKeyRotationLeavesAnIntactWritableStore() throws {
        try withStore { url in
            let chain = MemoryKeychain()
            let container = try open(url)
            let context = FallibleHistoryContext(container)
            let history = try HistoryService(modelContainer: container, keyStore: chain.store(), makeContext: { _ in
                context
            })
            history.addRecord(text: "保持", languages: [])
            context.failWrites = true
            #expect(throws: CocoaError.self) { try history.rotateKey(deviceOnly: true) }
            #expect(!history.deviceBound)
            #expect(chain.store().currentGeneration == nil)
            context.failWrites = false
            chain.denyNewKeys = true
            #expect(throws: HistoryKey.Failure.self) { try history.rotateKey(deviceOnly: false) }
            chain.denyNewKeys = false
            chain.corruptWrites = true
            #expect(throws: HistoryKey.Failure.self) { try history.rotateKey(deviceOnly: false) }
            history.addRecord(text: "追加", languages: [])
            let restored = try HistoryService(modelContainer: open(url), keyStore: chain.store())
            #expect(restored.fetchAll().map(\.text) == ["追加", "保持"])
        }
    }

    @Test func rotationRequiresApprovalAndReportsUnavailableStorage() async throws {
        let settings = SettingsService(userDefaults: TestUserDefaults.make())
        let history = try HistoryService(modelContainer: makeInMemoryModelContainer())
        let prefs = HistoryPreferences(settingsService: settings, historyService: history)
        let owner = OwnerAuthentication()
        settings.makeAuthenticationContext = { owner }
        prefs.requestRotation()
        #expect(prefs.showingRotationConfirmation)
        prefs.usePortableKey()
        await waitUntil("鍵更新の認証を中止") { !settings.authenticating }
        #expect(!prefs.rotationFailed)
        owner.approved = true
        prefs.useDeviceKey()
        await waitUntil("メモリ内ストアの鍵更新を拒否") { prefs.rotationFailed }
    }

    @Test func authenticatedRotationSurvivesRestartWithoutPreferences() async throws {
        let chain = MemoryKeychain()
        let settings = SettingsService(userDefaults: chain.defaults)
        settings.makeAuthenticationContext = {
            let owner = OwnerAuthentication()
            owner.approved = true
            return owner
        }
        let file = try makeStoreURL()
        defer { removeStore(at: file) }
        let history = try HistoryService(modelContainer: open(file), keyStore: chain.store())
        history.addRecord(text: "引き継ぎ", languages: ["ja"])
        let preferences = HistoryPreferences(settingsService: settings, historyService: history)
        preferences.useDeviceKey()
        await waitUntil("本人認証後に端末限定の鍵に更新") { history.deviceBound }
        chain.store().currentGeneration = nil
        let restored = try HistoryService(modelContainer: open(file), keyStore: chain.store())
        #expect(restored.deviceBound)
        #expect(restored.recentRecords.first?.text == "引き継ぎ")
        restored.deleteAll()
        let empty = try HistoryService(modelContainer: open(file), keyStore: chain.store())
        #expect(empty.deviceBound)
    }
}
