//
//  OnboardingWindow.swift
//  SnapOCR
//

import AppKit
import SwiftUI

private enum Constants {
    static let windowWidth: CGFloat = 500
    static let windowHeight: CGFloat = 500
}

/// オンボーディングウィンドウの管理クラス。
/// NSWindow + NSHostingView でオンボーディング画面を表示する。
@MainActor
final class OnboardingWindow: HostingWindow {
    private let permissionService: PermissionService

    init(settingsService settings: SettingsService, permissionService: PermissionService) {
        self.permissionService = permissionService
        let size = CGSize(width: Constants.windowWidth, height: Constants.windowHeight)
        super.init(size: size, styleMask: [.titled, .closable], settings: settings) {
            String(
                localized: "Welcome to SnapOCR",
                bundle: settings.localizationBundle,
                comment: "Onboarding window title"
            )
        }

        let contentView = OnboardingContainerView(
            settingsService: settings,
            permissionService: permissionService
        ) { [weak window] in
            window?.close()
        }
        .frame(width: size.width, height: size.height)
        window.contentView = NSHostingView(rootView: contentView)
    }

    // MARK: - NSWindowDelegate

    override func windowWillClose(_ notification: Notification) {
        // ウィンドウを閉じても onDisappear が来るとは限らないので、ポーリングはここでも止める
        permissionService.stopMonitoring()
        super.windowWillClose(notification)
    }
}
