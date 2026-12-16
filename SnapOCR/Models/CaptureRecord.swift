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

    func encrypt(using key: SymmetricKey) throws {
        if !legacyText.isEmpty { text = legacyText }
        guard !text.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        let id = recordID ?? UUID()
        let box = try AES.GCM.seal(Data(text.utf8), using: key, authenticating: metadata(id))
        guard let combined = box.combined else { throw CryptoKitError.incorrectParameterSize }
        recordID = id
        ciphertext = combined
        legacyText = ""
    }

    func unlock(using key: SymmetricKey) throws {
        guard let ciphertext, legacyText.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        let box = try AES.GCM.SealedBox(combined: ciphertext)
        // 旧形式だけが ID を持たない。認証失敗後に旧形式で再試行しない。
        let data = try AES.GCM.open(box, using: key, authenticating: recordID.map(metadata) ?? Data())
        guard let decoded = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadCorruptFile) }
        text = decoded
    }

    private func metadata(_ id: UUID) -> Data {
        // 永続化後も同じバイト列を再現し、区切り文字を含む言語コードも区別する。
        let time = timestamp.timeIntervalSinceReferenceDate.bitPattern
        var data = Data("SnapOCR.history.v1/\(id.uuidString)/\(time)/".utf8)
        for code in recognizedLanguages {
            data.append(contentsOf: "\(code.utf8.count):\(code)".utf8)
        }
        return data
    }
}
