//
//  ToastWindow.swift
//  SnapOCR
//

import AppKit
import SwiftUI

private enum Constants {
    static let windowWidth: CGFloat = 360
    static let maxWindowHeight: CGFloat = 200
    static let maxTextLines: Int = 5
    static let maxTextLength: Int = 500
    static let margin: CGFloat = 20
    static let dismissDelay: Duration = .seconds(2.5)
    static let errorDismissDelay: Duration = .seconds(4)
}

// MARK: - SwiftUI Content View

struct ToastContentView: View {
    let settings: SettingsService
    let systemImage: String
    let tint: Color
    let title: String
    let detail: String?
    var preferences = MaterialPreferences()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: systemImage)
                    .accessibilityHidden(true)
                    .foregroundStyle(tint)
                    .font(.system(size: 16, weight: .medium))

                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let detail {
                Text(detail)
                    .font(.system(size: 12))
                    .lineLimit(Constants.maxTextLines)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(Color.supportingText)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(width: Constants.windowWidth)
        .frame(maxHeight: Constants.maxWindowHeight)
        .background {
            ToastBackground(material: preferences.resolve(settings))
                .clipShape(.rect(cornerRadius: 12))
        }
    }
}

// MARK: - Toast Window

/// トースト通知ウィンドウの管理クラス。
/// OCR完了時などに画面右上へ一時的なトースト通知を表示する。
@MainActor
final class ToastWindow {
    static let shared = ToastWindow()
    private let present: (NSWindow, String) -> Void
    private(set) var window: NSWindow?
    private var dismissTask: Task<Void, Never>?

    init(present: @escaping (NSWindow, String) -> Void = { window, title in
        window.orderFrontRegardless()
        AccessibilityNotification.Announcement(title).post()
    }) {
        self.present = present
    }

    func show(text: String, settings: SettingsService) {
        let title = String(
            localized: "Copied to Clipboard",
            bundle: settings.localizationBundle,
            comment: "Toast notification title when OCR text is copied to clipboard"
        )
        show(
            ToastContentView(
                settings: settings,
                systemImage: "checkmark.circle.fill",
                tint: .success,
                title: title,
                detail: String(text.prefix(Constants.maxTextLength))
            ),
            dismissDelay: Constants.dismissDelay
        )
    }

    /// 失敗をユーザーに伝える。トーストの設定に関係なく表示する。
    func showError(message: String, settings: SettingsService) {
        show(
            ToastContentView(
                settings: settings,
                systemImage: "exclamationmark.triangle.fill",
                tint: .orange,
                title: message,
                detail: nil
            ),
            dismissDelay: Constants.errorDismissDelay
        )
    }

    // MARK: - Private

    private func show(_ content: ToastContentView, dismissDelay: Duration) {
        dismissTask?.cancel()
        window?.close()
        let hosting = NSHostingView(rootView: content)
        let fittedSize = hosting.fittingSize
        let clampedSize = CGSize(width: fittedSize.width, height: min(fittedSize.height, Constants.maxWindowHeight))
        hosting.frame = CGRect(origin: .zero, size: clampedSize)

        let win = NSWindow(
            contentRect: CGRect(origin: .zero, size: clampedSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.isReleasedWhenClosed = false
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = true
        win.level = .floating
        // フルスクリーンの Space でも結果やエラーが見えるようにする
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        win.ignoresMouseEvents = true
        win.contentView = hosting

        if let screen = NSScreen.main {
            let screenFrame = screen.visibleFrame
            let originX = screenFrame.maxX - clampedSize.width - Constants.margin
            let originY = screenFrame.maxY - clampedSize.height - Constants.margin
            win.setFrameOrigin(NSPoint(x: originX, y: originY))
        }

        self.window = win
        present(win, content.title)

        scheduleDismiss(after: dismissDelay)
    }

    private func scheduleDismiss(after delay: Duration) {
        dismissTask = Task { [weak self] in
            do {
                try await Task.sleep(for: delay)
            } catch {
                return
            }
            self?.fadeOutAndClose()
        }
    }

    private func fadeOutAndClose() {
        guard let win = window else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.3
            win.animator().alphaValue = 0
        } completionHandler: { [weak self, weak win] in
            Task { @MainActor in
                // フェード中に届いた新しい通知を古い完了処理で閉じない。
                guard let self, let win, self.window === win else { return }
                win.close()
                self.window = nil
                self.dismissTask = nil
            }
        }
    }
}
