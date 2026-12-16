import CryptoKit
import Foundation
import LocalAuthentication
import Security

nonisolated protocol HistoryDeviceKey: HPKEDiffieHellmanPrivateKey where PublicKey == P256.KeyAgreement.PublicKey {
    var dataRepresentation: Data { get }
}

extension SecureEnclave.P256.KeyAgreement.PrivateKey: HistoryDeviceKey {}

struct HistoryKey {
    enum Failure: Error {
        case invalidKey
        case keychain(OSStatus)
    }

    // Developer ID 配布ではアクセスグループ用のプロファイルを要求しない macOS のキーチェーンを使う。
    var read: (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus = SecItemCopyMatching
    var add: (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus = SecItemAdd
    var defaults: UserDefaults = .standard
    var generate: (Bool, SecAccessControl, LAContext?) throws -> any HistoryDeviceKey =
        SecureEnclave.P256.KeyAgreement.PrivateKey.init(compactRepresentable:accessControl:authenticationContext:)
    var restore: (Data, LAContext?) throws -> any HistoryDeviceKey =
        SecureEnclave.P256.KeyAgreement.PrivateKey.init(dataRepresentation:authenticationContext:)

    // 空の履歴で次に使う鍵だけを記録する。復元時はレコード自身の世代を優先する。
    var currentGeneration: String? {
        get { defaults.object(forKey: "historyKeyGeneration") as? String }
        nonmutating set { defaults.set(newValue, forKey: "historyKeyGeneration") }
    }

    func load(allowCreation: Bool, generation: String? = nil) throws -> SymmetricKey {
        guard let identifier = Bundle.main.bundleIdentifier else { throw Failure.invalidKey }
        let account = "AES-GCM" + (generation.map { ".\($0)" } ?? "")
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: identifier + ".history",
            kSecAttrAccount as String: account
        ]
        var query = item
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = read(query as CFDictionary, &result)
        if status == errSecSuccess {
            guard var data = result as? Data else { throw Failure.invalidKey }
            if generation?.hasPrefix("device-") == true {
                let wrapped = try PropertyListDecoder().decode(WrappedKey.self, from: data)
                data = try wrapped.open(with: restore(wrapped.handle, nil), account: account)
            }
            guard data.count == 32 else { throw Failure.invalidKey }
            return SymmetricKey(data: data)
        }
        // 鍵が見つからないときに別の鍵で書き始めると、復元後も履歴の一部しか読めなくなる。
        guard status == errSecItemNotFound, allowCreation else { throw Failure.keychain(status) }
        let key = SymmetricKey(size: .bits256)
        var attributes = item
        let bytes = key.withUnsafeBytes { Data($0) }
        if generation?.hasPrefix("device-") == true {
            guard let access = SecAccessControlCreateWithFlags(
                nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .privateKeyUsage, nil
            ) else { throw Failure.invalidKey }
            let deviceKey = try generate(true, access, nil)
            let wrapped = try WrappedKey(bytes, with: deviceKey, account: account)
            attributes[kSecValueData as String] = try PropertyListEncoder().encode(wrapped)
        } else {
            attributes[kSecValueData as String] = bytes
        }
        let added = add(attributes as CFDictionary, nil)
        guard added == errSecSuccess else { throw Failure.keychain(added) }
        return key
    }

    // キーチェーンには端末固有の秘密鍵の暗号化済み表現と、包んだ履歴鍵だけを保存する。
    private struct WrappedKey: Codable {
        let handle: Data
        let encapsulatedKey: Data
        let ciphertext: Data

        init(_ bytes: Data, with deviceKey: any HistoryDeviceKey, account: String) throws {
            var sender = try HPKE.Sender(
                recipientKey: deviceKey.publicKey, ciphersuite: .P256_SHA256_AES_GCM_256, info: Data(account.utf8)
            )
            handle = deviceKey.dataRepresentation
            encapsulatedKey = sender.encapsulatedKey
            ciphertext = try sender.seal(bytes)
        }

        func open(with deviceKey: any HistoryDeviceKey, account: String) throws -> Data {
            var recipient = try HPKE.Recipient(
                privateKey: deviceKey, ciphersuite: .P256_SHA256_AES_GCM_256,
                info: Data(account.utf8), encapsulatedKey: encapsulatedKey
            )
            return try recipient.open(ciphertext)
        }
    }
}
