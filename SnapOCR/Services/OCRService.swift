import CoreGraphics
import ImageIO
import VisionKit

struct OCRService: OCRServiceProtocol {
    // 初期化コストを抑えるため、複数回の解析で同じインスタンスを使う。
    private static let analyzer = ImageAnalyzer()

    func recognizeText(from image: CGImage, languages: [String]) async throws -> String {
        try Task.checkCancellation()
        var configuration = ImageAnalyzer.Configuration([.text])
        if !languages.isEmpty {
            configuration.locales = languages
        }

        let analysis = try await Self.analyzer.analyze(image, orientation: .up, configuration: configuration)
        return analysis.transcript
    }
}
