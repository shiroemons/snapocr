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

    @Test(arguments: [true, false])
    func disabledHistoryKeepsTheSameMenuRegardlessOfStoredText(glass: Bool) throws {
        settings.isLiquidGlassEnabled = glass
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

    @Test(arguments: [AppLanguage.english, .japanese], [true, false])
    func onboardingFitsItsWindow(language: AppLanguage, glass: Bool) {
        settings.appLanguage = language
        settings.isLiquidGlassEnabled = glass
        var granted = false
        let screenAccess = PermissionService { granted }
        defer { screenAccess.stopMonitoring() }
        var completed = false
        let flow = OnboardingFlow()
        let welcome = OnboardingContainerView(settingsService: settings, permissionService: screenAccess, flow: flow) {
            completed = true
        }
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

    @Test(arguments: [AppLanguage.english, .japanese], [true, false])
    func settingsFitAndOpeningTabsPreservesPreferences(language: AppLanguage, glass: Bool) throws {
        settings.appLanguage = language
        settings.isLiquidGlassEnabled = glass
        settings.ocrLanguages = ["ja", "zh-Hans", "en", "de", "fr", "es"]
        let login = LoginItemService(appService: MockLoginItemRegistering(status: .requiresApproval))
        let history = try HistoryService(modelContainer: makeInMemoryModelContainer())
        history.addRecord(text: "Saved", languages: [])
        let updates = UpdateService()
        let tabs = SettingsView(
            permissionService: permission, settingsService: settings, loginItemService: login,
            historyService: history, onShowOnboarding: {}, onShowHistory: {}, updater: updates.updater
        )
        #expect(tabs.panes == [.general, .ocr, .notifications, .history, .updates])
        expectFits(tabs.panePicker, width: 640, height: 52)
        for pane in tabs.panes {
            tabs.selection.wrappedValue = pane
            #expect(tabs.selection.wrappedValue == pane)
            #expect(NSHostingView(rootView: tabs).fittingSize == CGSize(width: 800, height: 600))
        }
        expectFits(GeneralSettingsView(
            permissionService: permission, settingsService: settings, loginItemService: login, onShowOnboarding: {}
        ))
        expectFits(OCRSettingsView(settingsService: settings))
        expectFits(UpdateSettingsView(settingsService: settings, updater: updates.updater))
        for enabled in [true, false] {
            settings.isHistoryEnabled = enabled
            settings.isCompletionSoundEnabled = enabled
            expectFits(NotificationSettingsView(settingsService: settings))
            let preferences = HistoryPreferences(settingsService: settings, historyService: history)
            expectFits(HistorySettingsView(preferences: preferences, onShowHistory: {}))
            #expect(settings.isHistoryEnabled == enabled)
            #expect(settings.isCompletionSoundEnabled == enabled)
            #expect(history.recordCount() == 1)
        }
        #expect(settings.ocrLanguages == ["ja", "zh-Hans", "en", "de", "fr", "es"])
        #expect(settings.isLiquidGlassEnabled == glass)
        #expect(login.requiresApproval)
    }
}

// MARK: - Liquid Glass

extension ViewLayoutTests {
    @Test(arguments: [
        (true, false, ColorSchemeContrast.standard, ControlMaterial.glass),
        (false, false, .standard, .standard),
        (true, true, .standard, .opaque),
        (false, true, .standard, .opaque),
        (true, false, .increased, .opaque),
        (false, false, .increased, .opaque),
        (true, true, .increased, .opaque),
        (false, true, .increased, .opaque)
    ])
    func controlMaterialRespectsAccessibilitySettings(
        glass: Bool, reduce: Bool, contrast: ColorSchemeContrast, expected: ControlMaterial
    ) {
        let material = ControlMaterial(glassEnabled: glass, reduceTransparency: reduce, contrast: contrast)
        #expect(material == expected)
        expectFits(WindowBackground(material: material))
        expectFits(material.barBackground, width: 500, height: 40)

        // 実行環境で透明度が低減されていても、明暗両方で履歴バーの余白と内容領域を確認する。
        for scheme in [ColorScheme.light, .dark] {
            let panel = Button("Capture") {}
                .modifier(PrimaryActionStyle())
                .environment(\.controlMaterial, material)
                .background { ToastBackground(material: material) }
                .environment(\.colorScheme, scheme)
            expectFits(panel, width: 320, height: 60)
            let capture = CaptureActionView(
                settingsService: settings, hotkeyLabel: "⌃⇧O", isPermissionGranted: true, onCapture: {}
            )
            .environment(\.controlMaterial, material)
            .environment(\.colorScheme, scheme)
            expectFits(capture, width: 320, height: 110)
            let bar = Color.clear
                .frame(width: 484, height: 32)
                .modifier(HistoryBarStyle())
                .environment(\.controlMaterial, material)
                .environment(\.colorScheme, scheme)
            let size = NSHostingView(rootView: bar).fittingSize
            let expectedSize = expected == .glass ? CGSize(width: 500, height: 48) : CGSize(width: 484, height: 32)
            #expect(size == expectedSize)
        }
    }

    @Test func changingGlassPreservesFilteredHistorySelection() throws {
        let history = try HistoryService(modelContainer: makeInMemoryModelContainer())
        history.addRecord(text: "Apple", languages: ["en"])
        history.addRecord(text: "Orange", languages: ["en"])
        let view = HistoryListView(settingsService: settings, historyService: history)
        let selection = view.selection
        selection.searchText = "App"
        selection.toggleEditing()
        let matches = history.fetchAll(searchText: selection.searchText)
        view.rows(for: matches).toggleAll()
        let selectedID = try #require(matches.first?.persistentModelID)
        let host = NSHostingController(rootView: view)
        host.view.frame.size = CGSize(width: 500, height: 400)
        host.view.layoutSubtreeIfNeeded()

        for enabled in [false, true] {
            settings.isLiquidGlassEnabled = enabled
            host.view.layoutSubtreeIfNeeded()
            #expect(selection.searchText == "App")
            #expect(selection.isEditing)
            #expect(selection.selectedIDs == [selectedID])
            #expect(history.recordCount() == 2)
        }
    }
}

// MARK: - History and Settings

extension ViewLayoutTests {
    @Test func reducingHistoryLimitOnlyDeletesAfterConfirmation() throws {
        let history = try HistoryService(modelContainer: makeInMemoryModelContainer())
        let preferences = HistoryPreferences(settingsService: settings, historyService: history)
        for index in 0...50 {
            history.addRecord(text: String(index), languages: [], timestamp: Date(timeIntervalSince1970: Double(index)))
        }
        preferences.maxCount = 200
        #expect(!preferences.confirmingLimit)
        #expect(settings.maxHistoryCount == 200)
        preferences.maxCount = 50
        #expect(preferences.confirmingLimit)
        #expect(preferences.maxCount == 50)
        #expect(settings.maxHistoryCount == 200)
        expectFits(HistorySettingsView(preferences: preferences, onShowHistory: {}))
        preferences.confirmingLimit = false
        preferences.confirmLimit()
        #expect(preferences.maxCount == 200)
        #expect(history.recordCount() == 51)
        preferences.maxCount = 50
        preferences.confirmLimit()
        #expect(!preferences.confirmingLimit)
        #expect(settings.maxHistoryCount == 50)
        #expect(history.recordCount() == 50)
        #expect(history.fetchAll().last?.text == "1")
    }

    @Test func turningOffHistoryOffersKeepDeleteAndCancellation() throws {
        let history = try HistoryService(modelContainer: makeInMemoryModelContainer())
        let preferences = HistoryPreferences(settingsService: settings, historyService: history)
        preferences.historyEnabled = false
        #expect(!settings.isHistoryEnabled)
        #expect(!preferences.showingDisableConfirmation)
        preferences.historyEnabled = true
        history.addRecord(text: "保存済み", languages: ["ja"])
        preferences.historyEnabled = false
        #expect(preferences.showingDisableConfirmation)
        preferences.showingDisableConfirmation = false
        #expect(settings.isHistoryEnabled)
        preferences.historyEnabled = false
        preferences.disableSaving()
        #expect(!settings.isHistoryEnabled)
        #expect(history.recordCount() == 1)
        preferences.historyEnabled = true
        preferences.requestDeleteAll()
        #expect(preferences.showingDeleteConfirmation)
        preferences.showingDeleteConfirmation = false
        #expect(history.recordCount() == 1)
        preferences.historyEnabled = false
        preferences.disableAndDelete()
        #expect(!settings.isHistoryEnabled)
        #expect(history.recordCount() == 0)
    }

    @Test func expandingHistoryChangesTheActionToCollapse() throws {
        var expanded = false
        let button = HistoryExpansionButton(
            isExpanded: Binding(get: { expanded }, set: { expanded = $0 }),
            bundle: try localizationBundle(for: "en")
        )
        #expect(button.title == "Show all")
        button.toggle()
        #expect(expanded)
        #expect(button.title == "Close")
        expectFits(button, width: 120, height: 40)
        button.toggle()
        #expect(!expanded)
    }

    @Test(arguments: [AppLanguage.english, .japanese], [true, false])
    func historyFitsAtMinimumSizeWithAndWithoutRecords(language: AppLanguage, glass: Bool) throws {
        settings.appLanguage = language
        settings.isLiquidGlassEnabled = glass
        let history = try HistoryService(modelContainer: makeInMemoryModelContainer())
        let view = HistoryListView(settingsService: settings, historyService: history)
        expectFits(view, width: 500, height: 400)
        history.addRecord(text: String(repeating: "長い行", count: 100), languages: ["ja"])
        expectFits(view, width: 500, height: 400)
        history.addRecord(text: "Another record", languages: ["en"])
        let rows = view.rows(for: history.fetchAll())
        // 一覧の遅延描画に依存せず、全文が収まる行と省略される行をどちらも検証する。
        for record in rows.records {
            expectFits(rows.row(for: record), width: 460, height: 150)
        }
        view.selection.toggleEditing()
        rows.toggleAll()
        expectFits(view, width: 500, height: 400)
        #expect(view.selection.selectedIDs.count == 2)
        for record in rows.records {
            expectFits(rows.row(for: record), width: 460, height: 150)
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
        let allRows = view.rows(for: history.fetchAll())
        let orangeRow = allRows.row(for: orange)
        #expect(!orangeRow.isCopied && !orangeRow.isEditing && !orangeRow.isSelected)
        orangeRow.onCopy()
        #expect(clipboard.lastCopiedText == "Orange")
        #expect(allRows.row(for: orange).isCopied)
        selection.toggleEditing()
        orangeRow.onCopy()
        #expect(allRows.row(for: orange).isSelected)
        #expect(clipboard.copyCallCount == 1)
        selection.searchText = "Apple"
        expectFits(view, width: 500, height: 400)
        let rows = view.rows(for: history.fetchAll(searchText: selection.searchText))
        for record in rows.records {
            let row = rows.row(for: record)
            #expect(row.isEditing && !row.isSelected && !row.isCopied)
        }
        let visible = Set(rows.records.map(\.persistentModelID))
        #expect(visible.count == 2)
        #expect(selection.visibleSelection(in: visible).isEmpty)
        rows.toggleAll()
        expectFits(view, width: 500, height: 400)
        #expect(selection.selectedIDs.count == 3)
        rows.toggleAll()
        #expect(selection.selectedIDs == [orange.persistentModelID])
        rows.toggleAll()
        rows.deleteSelected()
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
        view.rows(for: records).delete(IndexSet(integer: 0))
        #expect(selection.selectedIDs.count == 2)
        let rows = view.rows(for: history.fetchAll())
        rows.row(for: try #require(rows.records.first)).onDelete()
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
