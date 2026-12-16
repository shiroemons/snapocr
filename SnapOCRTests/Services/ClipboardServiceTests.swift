import AppKit
@testable import SnapOCR
import Testing

@Suite("ClipboardService Tests")
@MainActor
struct ClipboardServiceTests {
    @Test func expirationClearsOnlyTheOriginalCopy() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let service = ClipboardService(pasteboard: pasteboard)
        #expect(service.copy("A", clearAfter: .milliseconds(10)))
        // 並列テストでは、消去タイマーの開始と期限後の処理がどちらもメインアクターを待つ。
        await waitUntil("期限付きコピーの消去", timeout: .seconds(15)) {
            pasteboard.string(forType: .string) == nil
        }
        #expect(service.copy("B", clearAfter: .milliseconds(10)))
        #expect(service.copy("B"))
        try await Task.sleep(for: .milliseconds(50))
        #expect(pasteboard.string(forType: .string) == "B")
    }

    @Test func automaticClearingIsOptInAndPersists() {
        let defaults = TestUserDefaults.make()
        let settings = SettingsService(userDefaults: defaults)
        #expect(settings.clipboardLifetime == nil)
        settings.clearsClipboard = true
        #expect(SettingsService(userDefaults: defaults).clipboardLifetime == .seconds(60))
    }

    @Test func failedWriteIsReportedAndCanBeRetried() {
        let pasteboard = BusyPasteboard()
        let service = ClipboardService(pasteboard: pasteboard)
        #expect(!service.copy("first"))
        #expect(service.copy("retry"))
        #expect(pasteboard.text == "retry")
    }

    @Test(arguments: ["Hello World", "Line 1\nLine 2\nLine 3", "日本語テキスト\n縦書きサポート"])
    func copyWritesTextToPasteboard(text: String) {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }

        #expect(ClipboardService(pasteboard: pasteboard).copy(text))

        #expect(pasteboard.string(forType: .string) == text)
    }

    @Test func copyOverwritesPreviousContent() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let service = ClipboardService(pasteboard: pasteboard)

        #expect(service.copy("first text"))
        #expect(service.copy("second text"))

        #expect(pasteboard.string(forType: .string) == "second text")
    }

    @Test func copyingEmptyTextFailsAndKeepsExistingContent() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let service = ClipboardService(pasteboard: pasteboard)
        #expect(service.copy("existing"))

        #expect(service.copy("") == false)

        #expect(pasteboard.string(forType: .string) == "existing")
    }
}

private final class BusyPasteboard: PasteboardWriting {
    private(set) var changeCount = 0
    private(set) var text: String?

    func clearContents() -> Int {
        changeCount += 1
        text = nil
        return changeCount
    }

    func setString(_ string: String, forType dataType: NSPasteboard.PasteboardType) -> Bool {
        guard changeCount > 1, dataType == .string else { return false }
        text = string
        return true
    }
}
