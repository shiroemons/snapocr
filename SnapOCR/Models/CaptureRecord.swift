//
//  CaptureRecord.swift
//  SnapOCR
//
//  Created by Claude on 2026/03/25.
//

import CryptoKit
import Foundation
import SwiftData

/// OCR認識結果の履歴レコード。
/// 各キャプチャの認識テキスト・タイムスタンプ・認識言語を永続化する。
@Model
final class CaptureRecord {
    @Attribute(originalName: "text") private var legacyText: String = ""
    private(set) var ciphertext: Data?
    private(set) var recordID: UUID?
    private(set) var keyGeneration: String?
    @Transient private(set) var text: String = ""
    var timestamp: Date
    var recognizedLanguages: [String]

    init(
        text: String,
        timestamp: Date = .now,
        recognizedLanguages: [String] = []
    ) {
        self.text = text
        self.timestamp = timestamp
        self.recognizedLanguages = recognizedLanguages
    }

    func encrypt(using key: SymmetricKey, generation: String?) throws {
        if !legacyText.isEmpty { text = legacyText }
        guard !text.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        let id = recordID ?? UUID()
        let aad = metadata(id, generation: generation)
        let box = try AES.GCM.seal(Data(text.utf8), using: key, authenticating: aad)
        guard let combined = box.combined else { throw CryptoKitError.incorrectParameterSize }
        recordID = id
        keyGeneration = generation
        ciphertext = combined
        legacyText = ""
    }

    func unlock(using key: SymmetricKey) throws {
        guard let ciphertext, legacyText.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        text = try decrypt(ciphertext, using: key)
    }

    func decrypt(_ ciphertext: Data, using key: SymmetricKey) throws -> String {
        let box = try AES.GCM.SealedBox(combined: ciphertext)
        // 旧形式だけが ID を持たない。認証失敗後に旧形式で再試行しない。
        let aad = recordID.map { metadata($0, generation: keyGeneration) } ?? Data()
        let data = try AES.GCM.open(box, using: key, authenticating: aad)
        guard let decoded = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadCorruptFile) }
        return decoded
    }

    private func metadata(_ id: UUID, generation: String?) -> Data {
        // 永続化後も同じバイト列を再現し、区切り文字を含む言語コードも区別する。
        let time = timestamp.timeIntervalSinceReferenceDate.bitPattern
        var fields = "SnapOCR.history.v1/\(id.uuidString)/\(time)/"
        if let generation { fields += "key/\(generation)/" }
        for code in recognizedLanguages {
            fields += "\(code.utf8.count):\(code)"
        }
        return Data(fields.utf8)
    }
}
