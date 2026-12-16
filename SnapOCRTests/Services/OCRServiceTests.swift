import AppKit
@testable import SnapOCR
import Testing

extension WindowLifecycleTests {
    private func render(_ lines: [String], width: CGFloat = 960) throws -> CGImage {
        let bounds = CGRect(x: 0, y: 0, width: width, height: 120 * CGFloat(max(1, lines.count)) + 120)
        let image = NSImage(size: bounds.size, flipped: false) { @Sendable rect in
            NSColor.white.setFill()
            rect.fill()
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 90, weight: .medium),
                .foregroundColor: NSColor.black
            ]
            for (index, line) in lines.reversed().enumerated() {
                line.draw(at: CGPoint(x: 60, y: 60 + 120 * index), withAttributes: attributes)
            }
            return true
        }
        return try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
    }

    @Test func recognizesGeneratedTextWithAutomaticAndExplicitLanguage() async throws {
        let input = try render(["Hello World"])
        let service = OCRService()
        for languages in [[], ["en"]] {
            let text = try await service.recognizeText(from: input, languages: languages)
            #expect(text.trimmingCharacters(in: .whitespacesAndNewlines) == "Hello World")
        }
    }

    @Test func readsVerticalJapaneseFromTopToBottom() async throws {
        let input = try render("東京都新宿区".map(String.init), width: 210)
        let text = try await OCRService().recognizeText(from: input, languages: ["ja", "en"])
        #expect(text.filter { !$0.isWhitespace } == "東京都新宿区")
    }

    @Test func preservesNonemptyTranscriptAndItsLayout() async throws {
        let input = try render(["Different text"])
        let original = "  先頭\n\n次の行\t"
        let text = try await OCRService.resolve(original, image: input, languages: ["ja"])
        #expect(text == original)
    }

    @Test func cancellationStopsRetryAfterEmptyTranscript() async throws {
        let input = try render(["Hello World"])
        let task = Task { @MainActor in
            try await OCRService.resolve("", image: input, languages: [])
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func emptyTranscriptRecoversEnglishAndBilingualText() async throws {
        let english = try render(["Hello World"])
        for languages in [[], ["en"]] {
            let text = try await OCRService.resolve("", image: english, languages: languages)
            #expect(text == "Hello World")
        }
        let lines = ["東京都新宿区", "Hello World"]
        let input = try render(lines)
        let result = try await OCRService.resolve("  \n", image: input, languages: ["ja", "en"])
        #expect(result == lines.joined(separator: "\n"))
    }

    @Test func emptyTranscriptRecoversVerticalTextAndLeavesBlankImagesEmpty() async throws {
        let input = try render("東京都新宿区".map(String.init), width: 210)
        let text = try await OCRService.resolve("", image: input, languages: ["ja", "en"])
        #expect(text.filter { !$0.isWhitespace } == "東京都新宿区")
        let blank = try render([])
        let result = try await OCRService.resolve("", image: blank, languages: ["ja", "en"])
        #expect(result.isEmpty)
    }

    @Test func bilingualCopySurvivesBlankCaptureAndHistoryReload() async throws {
        let env = AppViewModelTestEnvironment()
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let container = try makeInMemoryModelContainer()
        let model = AppViewModel(
            permissionService: env.permission,
            hotkeyService: env.hotkey,
            settingsService: env.settings,
            historyService: try HistoryService(modelContainer: container),
            ocrService: OCRService(),
            captureService: env.capture,
            clipboardService: ClipboardService(pasteboard: pasteboard),
            notificationService: env.notification,
            regionSelector: env.regionSelector,
            captureCooldown: .zero
        )
        env.capture.captureRegionResult = try render(["東京都新宿区", "Hello World"])
        await model.captureAndWait()
        let copied = try #require(pasteboard.string(forType: .string))
        #expect(copied.trimmingCharacters(in: .whitespacesAndNewlines) == "東京都新宿区\nHello World")
        #expect(env.notification.lastNotifiedText == copied)
        #expect(env.notification.failureMessages.isEmpty)

        env.capture.captureRegionResult = try render([])
        await model.captureAndWait()
        #expect(pasteboard.string(forType: .string) == copied)
        #expect(env.notification.notifySuccessCallCount == 1)
        #expect(env.notification.failureMessages.count == 1)
        let reopened = try HistoryService(modelContainer: container)
        #expect(reopened.fetchAll().map(\.text) == [copied])
        #expect(reopened.fetchAll(searchText: "新宿").first?.recognizedLanguages == ["ja", "en"])
    }
}
