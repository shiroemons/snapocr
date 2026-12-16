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
        let box = try AES.GCM.seal(Data(text.utf8), using: key)
        guard let combined = box.combined else { throw CryptoKitError.incorrectParameterSize }
        ciphertext = combined
        legacyText = ""
    }

    func unlock(using key: SymmetricKey) throws {
        guard let ciphertext else { throw CocoaError(.fileReadCorruptFile) }
        let box = try AES.GCM.SealedBox(combined: ciphertext)
        let data = try AES.GCM.open(box, using: key)
        guard let decoded = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadCorruptFile) }
        text = decoded
    }
}
