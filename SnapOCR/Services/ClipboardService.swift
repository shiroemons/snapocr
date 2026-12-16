import AppKit
import os

@MainActor
protocol PasteboardWriting {
    var changeCount: Int { get }
    @discardableResult func clearContents() -> Int
    func setString(_ string: String, forType dataType: NSPasteboard.PasteboardType) -> Bool
}

extension NSPasteboard: PasteboardWriting {}

struct ClipboardService: ClipboardServiceProtocol {
    private static let logger = Logger(category: "ClipboardService")

    private let pasteboard: any PasteboardWriting

    init(pasteboard: any PasteboardWriting = NSPasteboard.general) {
        self.pasteboard = pasteboard
    }

    func copy(_ text: String, clearAfter lifetime: Duration? = nil) -> Bool {
        guard !text.isEmpty else {
            Self.logger.warning("Attempted to copy empty text to clipboard")
            return false
        }
        let ownership = pasteboard.clearContents()
        let success = pasteboard.setString(text, forType: .string)
        if !success {
            Self.logger.error("Failed to set string on pasteboard")
        } else if let lifetime {
            Task { @MainActor [pasteboard] in
                guard (try? await Task.sleep(for: lifetime)) != nil else { return }
                // 同じ文字列を再コピーした場合も、新しい所有者の内容は消さない。
                if pasteboard.changeCount == ownership { pasteboard.clearContents() }
            }
        }
        return success
    }
}
