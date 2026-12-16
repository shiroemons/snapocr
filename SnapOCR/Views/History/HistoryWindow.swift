//
//  HistoryWindow.swift
//  SnapOCR
//

import AppKit
import SwiftUI

private enum Constants {
    static let windowWidth: CGFloat = 500
    static let windowHeight: CGFloat = 400
}

/// OCR履歴ウィンドウの管理クラス。
/// NSWindow + NSHostingView で履歴一覧画面を表示する。
@MainActor
final class HistoryWindow: HostingWindow {
    private let settings: SettingsService

    init(settingsService settings: SettingsService, historyService: HistoryService) {
        self.settings = settings
        let size = CGSize(width: Constants.windowWidth, height: Constants.windowHeight)
        super.init(size: size, styleMask: [.titled, .closable, .resizable], settings: settings) {
            String(localized: "OCR History", bundle: settings.localizationBundle, comment: "History window title")
        }
        let rootView = HistoryListView(settingsService: settings, historyService: historyService)
            .frame(minWidth: Constants.windowWidth, minHeight: Constants.windowHeight)
        window.contentView = NSHostingView(rootView: rootView)
        window.contentMinSize = size
    }

    func windowDidResignKey(_: Notification) {
        if settings.locksHistory, window.attachedSheet == nil { window.close() }
    }
}
