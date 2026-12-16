//
//  HostingWindow.swift
//  SnapOCR
//

import AppKit
import Observation

@MainActor
class HostingWindow: NSObject, NSWindowDelegate {
    let window: NSWindow
    var onDismiss: (() -> Void)?
    private var titleTrackingTask: Task<Void, Never>?

    init(
        size: CGSize,
        styleMask: NSWindow.StyleMask,
        settings: SettingsService,
        title: @escaping () -> String
    ) {
        window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: styleMask,
            backing: .buffered,
            defer: false
        )
        super.init()
        window.title = title()
        window.isReleasedWhenClosed = false
        window.center()
        window.delegate = self
        titleTrackingTask = Task { [weak window] in
            for await _ in Observations({ settings.appLanguage }) {
                window?.title = title()
            }
        }
    }

    deinit {
        titleTrackingTask?.cancel()
    }

    func bringToFront() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_: Notification) {
        titleTrackingTask?.cancel()
        window.contentView = nil
        onDismiss?()
    }
}
