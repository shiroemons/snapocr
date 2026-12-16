import AppKit
@testable import SnapOCR
import Testing

@Suite("VisionKit OCR")
@MainActor
struct OCRServiceTests {
    @Test func recognizesGeneratedTextWithAutomaticAndExplicitLanguage() async throws {
        let bounds = CGRect(x: 0, y: 0, width: 960, height: 240)
        let image = NSImage(size: bounds.size, flipped: false) { @Sendable rect in
            NSColor.white.setFill()
            rect.fill()
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 90, weight: .medium),
                .foregroundColor: NSColor.black
            ]
            NSString(string: "Hello World").draw(at: CGPoint(x: 170, y: 60), withAttributes: attributes)
            return true
        }
        let input = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let service = OCRService()
        for languages in [[], ["en"]] {
            let text = try await service.recognizeText(from: input, languages: languages)
            #expect(text.trimmingCharacters(in: .whitespacesAndNewlines) == "Hello World")
        }
    }
}
