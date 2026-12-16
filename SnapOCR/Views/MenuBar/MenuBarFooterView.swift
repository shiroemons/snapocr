//
//  MenuBarFooterView.swift
//  SnapOCR
//

import SwiftUI

@MainActor
protocol MenuApplication: AnyObject {
    func terminate(_ sender: Any?)
    func orderFrontStandardAboutPanel(options: [NSApplication.AboutPanelOptionKey: Any])
}

extension NSApplication: MenuApplication {}

@MainActor
struct MenuBarFooterView: View {
    @Environment(\.openSettings) private var openSettings
    let settingsService: SettingsService
    let onDismissMenu: () -> Void
    let onCheckForUpdates: () -> Void
    let onQuit: () -> Void
    let application: any MenuApplication

    private var bundle: Bundle { settingsService.localizationBundle }

    private enum FooterButton {
        case settings, update, about, quit
    }

    @State private var hoveredButton: FooterButton?

    private static let versionString = versionLabel(in: .main)

    static func versionLabel(in bundle: Bundle) -> String {
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
        return "v\(version)"
    }

    func windowAction(_ open: @escaping () -> Void) -> () -> Void {
        {
            onDismissMenu()
            // LSUIElement のアプリは自動では前面に出ないため、ウィンドウを開く前に有効化する。
            NSApp.activate()
            open()
        }
    }

    func showAbout() {
        application.orderFrontStandardAboutPanel(options: [.version: ""])
    }

    var body: some View {
        HStack(spacing: 12) {
            footerButton(
                .settings,
                systemImage: "gear",
                label: String(localized: "Settings", bundle: bundle, comment: "Settings button in footer"),
                action: windowAction(openSettings.callAsFunction)
            )
            .keyboardShortcut(",", modifiers: .command)

            // メニューは onCheckForUpdates の呼び出し先で閉じる
            footerButton(
                .update,
                systemImage: "arrow.triangle.2.circlepath",
                label: String(
                    localized: "Check for Updates",
                    bundle: bundle,
                    comment: "Check for updates button in footer"
                ),
                action: onCheckForUpdates
            )

            Spacer()

            Text(Self.versionString)
                .font(.caption2)
                .foregroundStyle(Color.supportingText)
                .monospacedDigit()

            Spacer()

            footerButton(
                .about,
                systemImage: "info.circle",
                label: String(localized: "About SnapOCR", bundle: bundle, comment: "About button in footer"),
                action: windowAction(showAbout)
            )

            footerButton(
                .quit,
                systemImage: "power",
                label: String(localized: "Quit SnapOCR", bundle: bundle, comment: "Quit button in footer"),
                action: onQuit
            )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .onDisappear { hoveredButton = nil }
    }

    private func footerButton(
        _ id: FooterButton,
        systemImage: String,
        label: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body)
                .foregroundStyle(hoveredButton == id ? .primary : .secondary)
        }
        .buttonStyle(.plain)
        .onHover(perform: $hoveredButton.hoverAction(for: id))
        .help(label)
        .accessibilityLabel(label)
    }
}

#if DEBUG
#Preview {
    MenuBarFooterView(
        settingsService: SettingsService(), onDismissMenu: {}, onCheckForUpdates: {},
        onQuit: {}, application: NSApplication.shared
    )
    .frame(width: 320)
    .background(Color(NSColor.windowBackgroundColor))
}
#endif
