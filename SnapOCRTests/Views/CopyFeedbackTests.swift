@testable import SnapOCR
import SwiftData
import Testing

@Suite("CopyFeedback Tests")
@MainActor
struct CopyFeedbackTests {
    private let settings = SettingsService(userDefaults: TestUserDefaults.make())

    @Test func successfulCopyShowsTemporaryFeedback() async {
        let clipboard = MockClipboardService()
        let feedback = CopyFeedback(clipboardService: clipboard)
        let record = CaptureRecord(text: "Recognized text")

        let copy = feedback.copyAction(for: record, settings: settings)
        settings.clearsClipboard = true
        #expect(clipboard.copyCallCount == 0)
        copy()
        #expect(clipboard.lastLifetime == .seconds(60))

        #expect(clipboard.lastCopiedText == record.text)
        #expect(feedback.copiedRecordID == record.persistentModelID)
        // 並列テストでメインアクターが混雑すると、表示タイマーの開始自体が遅れる。
        await waitUntil("コピー完了表示が消える", timeout: .seconds(15)) { feedback.copiedRecordID == nil }
    }

    @Test func failedCopyDoesNotShowFeedback() {
        let clipboard = MockClipboardService()
        clipboard.copyResult = false
        let feedback = CopyFeedback(clipboardService: clipboard)
        let record = CaptureRecord(text: "Recognized text")

        feedback.copy(record, settings: settings)

        #expect(clipboard.lastCopiedText == record.text)
        #expect(feedback.copiedRecordID == nil)
    }

    @Test func resetClearsFeedbackImmediately() {
        let feedback = CopyFeedback(clipboardService: MockClipboardService())
        let record = CaptureRecord(text: "Recognized text")
        feedback.copy(record, settings: settings)
        #expect(feedback.copiedRecordID == record.persistentModelID)

        feedback.reset()

        #expect(feedback.copiedRecordID == nil)
    }
}
