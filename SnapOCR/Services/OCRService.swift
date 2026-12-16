import CoreGraphics
import CoreML
import Foundation
import ImageIO
import Vision
import VisionKit

struct OCRService: OCRServiceProtocol {
    // 初期化コストを抑えるため、複数回の解析で同じインスタンスを使う。
    private static let analyzer = ImageAnalyzer()

    func recognizeText(from image: CGImage, languages: [String]) async throws -> String {
        var configuration = ImageAnalyzer.Configuration([.text])
        if !languages.isEmpty {
            configuration.locales = languages
        }

        let analysis = try await Self.analyzer.analyze(image, orientation: .up, configuration: configuration)
        return try await Self.resolve(analysis.transcript, image: image, languages: languages)
    }

    static func resolve(_ transcript: String, image: CGImage, languages: [String]) async throws -> String {
        // 仮想 Mac では解析に成功しても結果が空になることがある。文字を得たときは VisionKit の読み順を保つ。
        guard transcript.allSatisfy(\.isWhitespace) else { return transcript }
        try Task.checkCancellation()
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = languages.isEmpty
        if !languages.isEmpty {
            request.recognitionLanguages = languages.map { Locale.Language(identifier: $0) }
        }
        for (stage, devices) in request.supportedComputeStageDevices {
            for case .cpu(let cpu) in devices {
                request.setComputeDevice(.cpu(cpu), for: stage)
            }
        }
        let observations = try await request.perform(on: image, orientation: .up)
        return observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}
