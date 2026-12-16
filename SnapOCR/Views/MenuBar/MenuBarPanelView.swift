//
//  MenuBarPanelView.swift
//  SnapOCR
//

import SwiftData
import SwiftUI

/// NSMenu + NSHostingView 内に表示するメニューバーパネル全体のコンテナ。
/// SwiftUI の Environment が NSMenu 内で正常に動作しない場合があるため、
/// サービスおよびアクションはコンストラクタ引数で直接注入する。
@MainActor
struct MenuBarPanelView: View {
    static let panelWidth: CGFloat = 320

    @Environment(\.colorScheme) private var scheme
    let permissionService: PermissionService
    let settingsService: SettingsService
    let historyService: HistoryService?
    let onCapture: () -> Void
    let onDismissMenu: () -> Void
    let onShowHistory: () -> Void
    let onCheckForUpdates: () -> Void
    let onQuit: () -> Void
    var application: any MenuApplication = NSApplication.shared
    var preferences = MaterialPreferences()

    private var bundle: Bundle { settingsService.localizationBundle }

    func openPermissions() {
        onDismissMenu()
        permissionService.openSystemSettings()
    }

    private var divider: some View {
        Divider()
            .opacity(0.5)
            .accessibilityHidden(true)
    }

    var body: some View {
        VStack(spacing: 0) {
            if !permissionService.isScreenCapturePermitted {
                PermissionWarningBanner(settingsService: settingsService, onOpenSettings: openPermissions)

                divider
            }

            CaptureActionView(
                settingsService: settingsService,
                hotkeyLabel: settingsService.hotkeyDisplayString,
                isPermissionGranted: permissionService.isScreenCapturePermitted,
                onCapture: onCapture
            )

            divider

            if let historyService {
                RecentCapturesView(
                    settingsService: settingsService,
                    historyService: historyService,
                    onShowHistory: onShowHistory
                )
                divider
            }

            MenuBarFooterView(
                settingsService: settingsService,
                onDismissMenu: onDismissMenu,
                onCheckForUpdates: onCheckForUpdates,
                onQuit: onQuit,
                application: application
            )
        }
        .frame(width: Self.panelWidth)
        .foregroundStyle(scheme == .dark ? Color.white : .black)
        // NSMenu の上下の余白と背景をつなげるため、項目全体に独自の下地を描かない。
        .environment(\.controlMaterial, preferences.resolve(settingsService))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(
            Text(
                String(
                    localized: "SnapOCR Menu Bar Panel",
                    bundle: bundle,
                    comment: "Accessibility label for the menu bar panel"
                )
            )
        )
    }
}

#if DEBUG
#Preview {
    let history = Result { try HistoryService(configuration: ModelConfiguration(isStoredInMemoryOnly: true)) }
    switch history {
    case .success(let service):
        MenuBarPanelView(
            permissionService: PermissionService(),
            settingsService: SettingsService(),
            historyService: service,
            onCapture: {}, onDismissMenu: {}, onShowHistory: {}, onCheckForUpdates: {}, onQuit: {}
        )
    case .failure(let error):
        Text(verbatim: error.localizedDescription)
    }
}
#endif
