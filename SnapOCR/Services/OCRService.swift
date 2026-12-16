import CoreGraphics
import ImageIO
import VisionKit

struct OCRService: OCRServiceProtocol {
    /// Shared analyzer instance reused across requests to avoid repeated initialization cost.
    /// ImageAnalyzer is documented as safe to reuse across multiple analysis calls.
    private static let analyzer = ImageAnalyzer()

    func recognizeText(from image: CGImage, languages: [String]) async throws -> String {
        var configuration = ImageAnalyzer.Configuration([.text])
        if !languages.isEmpty {
            configuration.locales = languages
        }

        let analysis = try await Self.analyzer.analyze(image, orientation: .up, configuration: configuration)
        return analysis.transcript
    }
}
