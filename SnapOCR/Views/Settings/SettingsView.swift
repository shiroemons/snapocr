//
//  SettingsView.swift
//  SnapOCR
//

@preconcurrency import Sparkle
import SwiftUI

enum SettingsPane: String, CaseIterable {
    case general, ocr, notifications, history, updates

    func title(bundle: Bundle) -> String {
        switch self {
        case .general:
            String(localized: "General", bundle: bundle, comment: "General settings tab title")
        case .ocr:
            String(localized: "OCR", bundle: bundle, comment: "OCR settings tab title")
        case .notifications:
            String(localized: "Notifications", bundle: bundle, comment: "Notifications settings tab title")
        case .history:
            String(localized: "History", bundle: bundle, comment: "History settings tab title")
        case .updates:
            String(localized: "Updates", bundle: bundle, comment: "Updates settings tab title")
        }
    }
}

@MainActor
struct SettingsView: View {
    let permissionService: PermissionService
    let settingsService: SettingsService
    let loginItemService: LoginItemService
    let historyService: HistoryService?
    let onShowOnboarding: () -> Void
    let onShowHistory: () -> Void
    let updater: SPUUpdater

    private var bundle: Bundle { settingsService.localizationBundle }

    var panes: [SettingsPane] {
        SettingsPane.allCases.filter { $0 != .history || historyService != nil }
    }

    var selection: Binding<SettingsPane> {
        Binding(
            get: {
                // 履歴が一時的に使えない場合も、保存した選択は書き換えない。
                let saved = settingsService.settingsPane
                return panes.contains(saved) ? saved : .general
            },
            set: { settingsService.settingsPane = $0 }
        )
    }

    var panePicker: some View {
        Picker(String(localized: "Settings", bundle: bundle), selection: selection) {
            ForEach(panes, id: \.self) { pane in
                Text(pane.title(bundle: bundle)).tag(pane)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    var body: some View {
        let pane = selection.wrappedValue
        paneContent(pane)
            .frame(width: 800, height: 600)
            .scrollContentBackground(.hidden)
            .modifier(WindowBackdrop(settings: settingsService, isSettingsWindow: true))
            .navigationTitle(pane.title(bundle: bundle))
            .toolbar {
                ToolbarItem(placement: .principal) { panePicker }
            }
            .windowMinimizeBehavior(.disabled)
            .windowResizeBehavior(.disabled)
            .windowFullScreenBehavior(.disabled)
    }

    @ViewBuilder
    private func paneContent(_ pane: SettingsPane) -> some View {
        switch pane {
        case .general:
            GeneralSettingsView(
                permissionService: permissionService,
                settingsService: settingsService,
                loginItemService: loginItemService,
                onShowOnboarding: onShowOnboarding
            )
        case .ocr:
            OCRSettingsView(settingsService: settingsService)
        case .notifications:
            NotificationSettingsView(settingsService: settingsService)
        case .history:
            if let historyService {
                HistorySettingsView(
                    preferences: HistoryPreferences(settingsService: settingsService, historyService: historyService),
                    onShowHistory: onShowHistory
                )
            }
        case .updates:
            UpdateSettingsView(settingsService: settingsService, updater: updater)
        }
    }
}
