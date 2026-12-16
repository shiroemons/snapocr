import AppKit
import Carbon.HIToolbox
import ServiceManagement
@testable import SnapOCR
import SwiftUI
import Testing

@Suite("View Layout Tests")
@MainActor
struct ViewLayoutTests {
    private let settings = SettingsService(userDefaults: TestUserDefaults.make())
    private let permission = PermissionService(preflight: { false })

    @Test func disabledHistoryKeepsTheSameMenuRegardlessOfStoredText() throws {
        let history = try HistoryService(modelContainer: makeInMemoryModelContainer())
        let panel = MenuBarPanelView(
            permissionService: permission, settingsService: settings, historyService: history,
            onCapture: {}, onDismissMenu: {}, onShowHistory: {}, onCheckForUpdates: {}, onQuit: {}
        )
        settings.isHistoryEnabled = false
        let empty = NSHostingView(rootView: panel).fittingSize
        #expect(empty.width == MenuBarPanelView.panelWidth)
        #expect(empty.height > 0)

        history.addRecord(text: "One\nTwo\nThree\nFour\nFive", languages: [])
        #expect(NSHostingView(rootView: panel).fittingSize == empty)
        settings.isHistoryEnabled = true
        #expect(NSHostingView(rootView: panel).fittingSize.height > empty.height)
        #expect(history.recordCount() == 1)
    }

    @Test(arguments: [AppLanguage.english, .japanese])
    func onboardingFitsItsWindow(language: AppLanguage) {
        settings.appLanguage = language
        let welcome = OnboardingContainerView(settingsService: settings, permissionService: permission, onComplete: {})
        expectFits(welcome, width: 500, height: 500)
        defer { permission.stopMonitoring() }
        let step = PermissionStepView(permissionService: permission, settingsService: settings)
        expectFits(step, width: 500, height: 380)
        settings.hotkeyKeyCode = UInt32(kVK_ANSI_K)
        expectFits(HotkeyStepView(settingsService: settings), width: 500, height: 400)
        expectFits(CompletionStepView(settingsService: settings), width: 500, height: 340)
        #expect(!settings.hasCompletedOnboarding)
        #expect(!settings.isRecordingHotkey)
    }

    @Test(arguments: [AppLanguage.english, .japanese])
    func settingsFitAndOpeningTabsPreservesPreferences(language: AppLanguage) throws {
        settings.appLanguage = language
        settings.ocrLanguages = ["ja", "zh-Hans", "en", "de", "fr", "es"]
        let login = LoginItemService(appService: MockLoginItemRegistering(status: .requiresApproval))
        let history = try HistoryService(modelContainer: makeInMemoryModelContainer())
        history.addRecord(text: "Saved", languages: [])
        let updates = UpdateService()
        let tabs = SettingsView(
            permissionService: permission, settingsService: settings, loginItemService: login,
            historyService: history, onShowOnboarding: {}, onShowHistory: {}, updater: updates.updater
        )
        #expect(NSHostingView(rootView: tabs).fittingSize == CGSize(width: 800, height: 600))
        expectFits(GeneralSettingsView(
            permissionService: permission, settingsService: settings, loginItemService: login, onShowOnboarding: {}
        ))
        expectFits(OCRSettingsView(settingsService: settings))
        expectFits(UpdateSettingsView(settingsService: settings, updater: updates.updater))
        for enabled in [true, false] {
            settings.isHistoryEnabled = enabled
            settings.isCompletionSoundEnabled = enabled
            expectFits(NotificationSettingsView(settingsService: settings))
            expectFits(HistorySettingsView(settingsService: settings, historyService: history, onShowHistory: {}))
            #expect(settings.isHistoryEnabled == enabled)
            #expect(settings.isCompletionSoundEnabled == enabled)
            #expect(history.recordCount() == 1)
        }
        #expect(settings.ocrLanguages == ["ja", "zh-Hans", "en", "de", "fr", "es"])
        #expect(login.requiresApproval)
    }

    @Test func historyFitsAtMinimumSizeWithAndWithoutRecords() throws {
        let history = try HistoryService(modelContainer: makeInMemoryModelContainer())
        let view = HistoryListView(settingsService: settings, historyService: history)
        expectFits(view, width: 500, height: 400)
        history.addRecord(text: String(repeating: "長い行", count: 100), languages: ["ja"])
        expectFits(view, width: 500, height: 400)
        let record = try #require(history.recentRecords.first)
        for editing in [true, false] {
            let row = HistoryRowView(
                record: record, settingsService: settings, isCopied: false,
                isEditing: editing, isSelected: editing, onCopy: {}, onDelete: {}
            )
            expectFits(row, width: 460, height: 150)
        }
    }

    private func expectFits(
        _ view: some View,
        width: CGFloat = 800,
        height: CGFloat = 600,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let host = NSHostingController(rootView: view)
        let available = CGSize(width: width, height: height)
        host.view.frame.size = available
        host.view.layoutSubtreeIfNeeded()
        let size = host.sizeThatFits(in: available)
        #expect(size.width > 0, sourceLocation: sourceLocation)
        #expect(size.width <= width, sourceLocation: sourceLocation)
        #expect(size.height > 0, sourceLocation: sourceLocation)
        #expect(size.height <= height, sourceLocation: sourceLocation)
    }
}
