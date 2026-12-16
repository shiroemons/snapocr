import AppKit
import Carbon.HIToolbox
import ServiceManagement
@testable import SnapOCR
import SwiftData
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
        var granted = false
        let screenAccess = PermissionService { granted }
        defer { screenAccess.stopMonitoring() }
        var completed = false
        let welcome = OnboardingContainerView(settingsService: settings, permissionService: screenAccess) {
            completed = true
        }
        let flow = welcome.flow
        flow.retreat()
        #expect(flow.step == .welcome)
        expectFits(welcome, width: 500, height: 500)
        flow.advance()
        #expect(flow.step == .permission)
        #expect(welcome.needsPermission)
        expectFits(welcome, width: 500, height: 500)
        flow.retreat()
        #expect(flow.step == .welcome)
        flow.advance()
        flow.advance()
        #expect(flow.step == .hotkey)
        #expect(!welcome.needsPermission)
        flow.retreat()
        granted = true
        screenAccess.checkPermission()
        #expect(flow.step == .permission)
        #expect(!welcome.needsPermission)
        expectFits(welcome, width: 500, height: 500)
        flow.advance()
        settings.hotkeyKeyCode = UInt32(kVK_ANSI_K)
        expectFits(welcome, width: 500, height: 500)
        welcome.finish()
        #expect(!completed)
        flow.advance()
        flow.advance()
        flow.retreat()
        #expect(flow.step == .completion)
        expectFits(welcome, width: 500, height: 500)
        #expect(!settings.hasCompletedOnboarding)
        #expect(!settings.isRecordingHotkey)
        welcome.finish()
        #expect(completed)
        #expect(settings.hasCompletedOnboarding)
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

    @Test func languageTogglesProtectTheLastLanguageAndDoNotAddDuplicates() throws {
        let view = OCRSettingsView(settingsService: settings)
        let english = try #require(OCRLanguageDefinition.allLanguages.first { $0.code == "en" })
        let japanese = try #require(OCRLanguageDefinition.allLanguages.first { $0.code == "ja" })
        let englishToggle = view.languageBinding(for: english)
        let japaneseToggle = view.languageBinding(for: japanese)
        englishToggle.wrappedValue = false
        #expect(!englishToggle.wrappedValue)
        japaneseToggle.wrappedValue = false
        #expect(japaneseToggle.wrappedValue)
        #expect(settings.ocrLanguages == ["ja"])
        englishToggle.wrappedValue = true
        englishToggle.wrappedValue = true
        #expect(settings.ocrLanguages == ["ja", "en"])
    }

    @Test func grantedRecordingDeniedNotificationsAndLastUpdateFitSettings() {
        let granted = PermissionService { true }
        granted.checkPermission()
        let login = LoginItemService(appService: MockLoginItemRegistering(status: .enabled))
        expectFits(GeneralSettingsView(
            permissionService: granted, settingsService: settings, loginItemService: login, onShowOnboarding: {}
        ))
        expectFits(NotificationSettingsView(settingsService: settings, isAuthorizationDenied: true))
        let updates = UpdateService()
        expectFits(UpdateSettingsView(settingsService: settings, updater: updates.updater, lastUpdateCheckDate: .now))
        for name in NotificationSettingsView.availableSounds {
            #expect(NSSound(named: NSSound.Name(name)) != nil, "利用できない通知音 \(name)")
        }
    }

    @Test func filteredDeletionKeepsHiddenSelectionsAndNeverCopiesWhileEditing() throws {
        let history = try HistoryService(modelContainer: makeInMemoryModelContainer())
        for text in ["Apple", "Orange", "Apple pie"] {
            history.addRecord(text: text, languages: ["en"])
        }
        let clipboard = MockClipboardService()
        let view = HistoryListView(
            settingsService: settings, historyService: history, copyFeedback: CopyFeedback(clipboardService: clipboard)
        )
        let selection = view.selection
        let orange = try #require(history.fetchAll(searchText: "Orange").first)
        view.activate(orange)
        #expect(clipboard.lastCopiedText == "Orange")
        selection.toggleEditing()
        view.activate(orange)
        #expect(clipboard.copyCallCount == 1)
        selection.searchText = "Apple"
        expectFits(view, width: 500, height: 400)
        let visible = Set(history.fetchAll(searchText: selection.searchText).map(\.persistentModelID))
        #expect(visible.count == 2)
        #expect(selection.visibleSelection(in: visible).isEmpty)
        selection.toggle(visible)
        expectFits(view, width: 500, height: 400)
        #expect(selection.selectedIDs.count == 3)
        selection.toggle(visible)
        #expect(selection.selectedIDs == [orange.persistentModelID])
        selection.toggle(visible)
        view.deleteSelected(selection.visibleSelection(in: visible))
        expectFits(view, width: 500, height: 400)
        #expect(history.fetchAll().map(\.text) == ["Orange"])
        selection.clearSearch()
        #expect(selection.searchText.isEmpty)
        #expect(selection.selectedIDs == [orange.persistentModelID])
        selection.toggleEditing()
        #expect(selection.selectedIDs.isEmpty)
    }

    @Test func rowAndBulkDeletionKeepTheSelectionInSync() throws {
        let history = try HistoryService(modelContainer: makeInMemoryModelContainer())
        for text in ["One", "Two", "Three"] {
            history.addRecord(text: text, languages: ["en"])
        }
        let view = HistoryListView(settingsService: settings, historyService: history)
        let selection = view.selection
        selection.toggleEditing()
        let records = history.fetchAll()
        selection.toggle(Set(records.map(\.persistentModelID)))
        view.delete(IndexSet(integer: 0), in: records)
        #expect(selection.selectedIDs.count == 2)
        view.delete(try #require(history.recentRecords.first))
        #expect(selection.selectedIDs.count == 1)
        selection.requestDeleteAll()
        #expect(selection.showDeleteAllConfirmation)
        #expect(history.recordCount() == 1)
        view.deleteAll()
        #expect(history.recordCount() == 0)
        #expect(selection.selectedIDs.isEmpty)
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
