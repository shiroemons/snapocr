import Foundation
@testable import SnapOCR
import SwiftData
import Testing

@Suite("CopyFeedback Tests")
@MainActor
struct CopyFeedbackTests {
    @Test func successfulCopyShowsTemporaryFeedback() async {
        let clipboard = MockClipboardService()
        let feedback = CopyFeedback(clipboardService: clipboard)
        let record = CaptureRecord(text: "Recognized text")

        let copy = feedback.copyAction(for: record, bundle: .main)
        #expect(clipboard.copyCallCount == 0)
        copy()

        #expect(clipboard.lastCopiedText == record.text)
        #expect(feedback.copiedRecordID == record.persistentModelID)
        await waitUntil("コピー完了表示が消える") { feedback.copiedRecordID == nil }
    }

    @Test func failedCopyDoesNotShowFeedback() {
        let clipboard = MockClipboardService()
        clipboard.copyResult = false
        let feedback = CopyFeedback(clipboardService: clipboard)
        let record = CaptureRecord(text: "Recognized text")

        feedback.copy(record, bundle: .main)

        #expect(clipboard.lastCopiedText == record.text)
        #expect(feedback.copiedRecordID == nil)
    }

    @Test func resetClearsFeedbackImmediately() {
        let feedback = CopyFeedback(clipboardService: MockClipboardService())
        let record = CaptureRecord(text: "Recognized text")
        feedback.copy(record, bundle: .main)
        #expect(feedback.copiedRecordID == record.persistentModelID)

        feedback.reset()

        #expect(feedback.copiedRecordID == nil)
    }
}
