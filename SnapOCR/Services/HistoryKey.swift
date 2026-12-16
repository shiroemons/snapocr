import CryptoKit
import Foundation
import Security

enum HistoryKey {
    enum Failure: Error {
        case invalidKey
        case keychain(OSStatus)
    }

    // Developer ID 配布ではアクセスグループ用のプロファイルを要求しない macOS のキーチェーンを使う。
    static func load(
        allowCreation: Bool,
        read: (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus = SecItemCopyMatching,
        add: (CFDictionary, UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus = SecItemAdd
    ) throws -> SymmetricKey {
        guard let identifier = Bundle.main.bundleIdentifier else { throw Failure.invalidKey }
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: identifier + ".history",
            kSecAttrAccount as String: "AES-GCM"
        ]
        var query = item
        query[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = read(query as CFDictionary, &result)
        if status == errSecSuccess {
            guard let data = result as? Data, data.count == 32 else { throw Failure.invalidKey }
            return SymmetricKey(data: data)
        }
        // 鍵が見つからないときに別の鍵で書き始めると、復元後も履歴の一部しか読めなくなる。
        guard status == errSecItemNotFound, allowCreation else { throw Failure.keychain(status) }
        let key = SymmetricKey(size: .bits256)
        var attributes = item
        attributes[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        let added = add(attributes as CFDictionary, nil)
        guard added == errSecSuccess else { throw Failure.keychain(added) }
        return key
    }
}
