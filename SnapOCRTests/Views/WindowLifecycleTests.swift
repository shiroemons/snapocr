import AppKit
@testable import SnapOCR
import SwiftData
import SwiftUI
import Testing

@Suite("Window lifecycle, ScreenCaptureKit and VisionKit", .serialized)
@MainActor
struct WindowLifecycleTests {
    private let settings = SettingsService(userDefaults: TestUserDefaults.make())
    private let permission = PermissionService(preflight: { false })

    @Test func completingSetupClosesTheWindowAndPersistsCompletion() throws {
        let welcome = OnboardingWindow(settingsService: settings, permissionService: permission)
        let host = try #require(welcome.window.contentView as? NSHostingView<OnboardingContainerView>)
        let content = host.rootView
        #expect(!settings.hasCompletedOnboarding)
        content.flow.advance()
        content.flow.advance()
        content.flow.advance()
        content.finish()
        #expect(settings.hasCompletedOnboarding)
        #expect(welcome.window.contentView == nil)
    }

    @Test func windowsFollowLanguageAndReleaseContentWhenClosed() async throws {
        settings.appLanguage = .english
        let history = try HistoryService(modelContainer: makeInMemoryModelContainer())
        history.addRecord(text: "Window test", languages: [])
        let list = HistoryWindow(settingsService: settings, historyService: history)
        let welcome = OnboardingWindow(settingsService: settings, permissionService: permission)
        #expect(list.window.title == "OCR History")
        #expect(list.window.styleMask.contains(.resizable))
        #expect(list.window.contentMinSize == CGSize(width: 500, height: 400))
        #expect(welcome.window.title == "Welcome to SnapOCR")
        #expect(!welcome.window.styleMask.contains(.resizable))
        #expect(list.window.contentView != nil)
        #expect(welcome.window.contentView != nil)
        settings.appLanguage = .japanese
        await waitUntil("両ウィンドウの日本語タイトル") {
            list.window.title == "OCR 履歴" && welcome.window.title == "SnapOCR へようこそ"
        }
        var closed = 0
        for host in [list as HostingWindow, welcome] {
            host.onDismiss = { closed += 1 }
            host.window.close()
            #expect(host.window.contentView == nil)
        }
        #expect(closed == 2)
        #expect(!settings.hasCompletedOnboarding)
        #expect(history.recordCount() == 1)
    }

    @Test func openingMenuRefreshesPermissionsAndAccessibleIcon() throws {
        let delegate = AppDelegate(
            defaults: TestUserDefaults.make(), permissionService: PermissionService { true },
            hotkeyService: MockHotkeyService()
        ) { _ in
            try HistoryService(modelContainer: makeInMemoryModelContainer())
        }
        delegate.settingsService.appLanguage = .japanese
        #expect(delegate.makeStatusItemIcon(symbolName: "snapocr.missing") == nil)
        let warning = try #require(delegate.makeStatusItemIcon())
        #expect(warning.accessibilityDescription == "SnapOCR: 画面収録の権限が必要です")
        #expect(warning.tiffRepresentation != nil)
        let menu = delegate.makeMenu()
        let panel = try #require(menu.items.first?.view)
        #expect(menu.delegate === delegate)
        #expect(menu.items.count == 1)
        #expect(panel.frame.width == MenuBarPanelView.panelWidth)
        delegate.menuWillOpen(menu)
        #expect(delegate.permissionService.isScreenCapturePermitted)
        #expect(delegate.makeStatusItemIcon()?.accessibilityDescription == "SnapOCR")
        #expect(menu.items.first?.view === panel)
        #expect(panel.frame.height > 0)
    }

    @Test func launchReflectsPermissionAndAppearanceUntilTermination() async throws {
        var allowed = true
        let hotkey = MockHotkeyService()
        let delegate = AppDelegate(
            defaults: TestUserDefaults.make(), permissionService: PermissionService { allowed }, hotkeyService: hotkey
        ) { _ in
            try HistoryService(modelContainer: makeInMemoryModelContainer())
        }
        delegate.settingsService.hasCompletedOnboarding = true
        delegate.settingsService.appLanguage = .english
        delegate.settingsService.appearanceMode = .dark
        let originalAppearance = NSApp.appearance
        defer { NSApp.appearance = originalAppearance }
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        defer { delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification)) }
        #expect(hotkey.isRegistered)
        #expect(delegate.onboardingWindow == nil)
        #expect(NSApp.appearance?.name == .darkAqua)
        let item = try #require(delegate.statusItem)
        let panel = try #require(item.menu?.items.first?.view as? NSHostingView<MenuBarPanelView>)
        panel.rootView.onDismissMenu()
        panel.rootView.onShowHistory()
        let list = try #require(delegate.historyWindow)
        defer { list.window.close() }
        panel.rootView.onShowHistory()
        #expect(delegate.historyWindow === list)
        #expect(list.window.isVisible)
        allowed = false
        delegate.applicationDidBecomeActive(Notification(name: NSApplication.didBecomeActiveNotification))
        delegate.settingsService.appearanceMode = .light
        await waitUntil("権限と外観の再反映") {
            NSApp.appearance?.name == .aqua &&
                item.button?.image?.accessibilityDescription == "SnapOCR: screen recording permission required"
        }
        delegate.settingsService.appearanceMode = .system
        await waitUntil("システムの外観に戻す") { NSApp.appearance == nil }
    }

    @Test func unavailableHistoryDoesNotPreventLaunchingOrChangePreferences() throws {
        var attempts: [Bool] = []
        var announcements: [String] = []
        let hotkey = MockHotkeyService()
        let delegate = AppDelegate(
            defaults: TestUserDefaults.make(), permissionService: PermissionService { true },
            hotkeyService: hotkey, toast: ToastWindow { _, title in announcements.append(title) }
        ) { configuration in
            attempts.append(configuration.isStoredInMemoryOnly)
            throw CocoaError(.fileWriteOutOfSpace)
        }
        delegate.settingsService.hasCompletedOnboarding = true
        delegate.settingsService.appLanguage = .japanese
        let originalAppearance = NSApp.appearance
        defer {
            delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
            NSApp.appearance = originalAppearance
        }
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        #expect(attempts == [false, true])
        #expect(announcements == ["履歴を利用できません。新しいキャプチャは保存されません。"])
        #expect(hotkey.isRegistered)
        let panel = try #require(delegate.statusItem?.menu?.items.first?.view as? NSHostingView<MenuBarPanelView>)
        #expect(panel.rootView.historyService == nil)
        #expect(panel.fittingSize.height > 0)
        delegate.showHistoryWindow()
        #expect(delegate.historyWindow == nil)
        #expect(delegate.settingsService.isHistoryEnabled)
        let tabs = SettingsView(
            permissionService: delegate.permissionService, settingsService: delegate.settingsService,
            loginItemService: delegate.loginItemService, historyService: delegate.historyService,
            onShowOnboarding: delegate.showOnboarding, onShowHistory: delegate.showHistoryWindow,
            updater: delegate.updateService.updater
        )
        #expect(NSHostingView(rootView: tabs).fittingSize == CGSize(width: 800, height: 600))
        #expect(attempts.count == 2)
    }

    @Test func missingPermissionReopensSetupAndHistoryFailureKeepsSessionUsable() throws {
        var announcements: [String] = []
        let hotkey = MockHotkeyService()
        let delegate = AppDelegate(
            defaults: TestUserDefaults.make(), permissionService: permission, hotkeyService: hotkey,
            toast: ToastWindow { _, title in announcements.append(title) }
        ) { configuration in
            guard configuration.isStoredInMemoryOnly else { throw HistoryKey.Failure.invalidKey }
            return try HistoryService(configuration: configuration)
        }
        delegate.settingsService.hasCompletedOnboarding = true
        delegate.settingsService.appLanguage = .english
        let originalAppearance = NSApp.appearance
        defer { NSApp.appearance = originalAppearance }
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        defer {
            delegate.onboardingWindow?.window.close()
            delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
            #expect(delegate.statusItem == nil)
            #expect(!hotkey.isRegistered)
        }
        #expect(announcements == ["History could not be loaded. New captures will be lost when you quit."])
        let history = try #require(delegate.historyService)
        history.addRecord(text: "Session", languages: ["en"])
        #expect(history.fetchAll().map(\.text) == ["Session"])
        let welcome = try #require(delegate.onboardingWindow)
        delegate.showOnboarding()
        #expect(delegate.onboardingWindow === welcome)
        welcome.window.close()
        #expect(delegate.onboardingWindow == nil)
    }
}
