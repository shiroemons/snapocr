import AppKit
import LocalAuthentication
@testable import SnapOCR
import SwiftData
import SwiftUI
import Testing

final class OwnerAuthentication: LAContext {
    var approved = false
    var requests = 0

    override func evaluatePolicy(
        _ policy: LAPolicy,
        localizedReason: String,
        reply: @escaping @Sendable (Bool, (any Error)?) -> Void
    ) {
        #expect(policy == .deviceOwnerAuthentication)
        #expect(!localizedReason.isEmpty)
        requests += 1
        let result = approved
        Task { reply(result, nil) }
    }
}

@Suite("Window lifecycle, ScreenCaptureKit and VisionKit", .serialized)
@MainActor
struct WindowLifecycleTests {
    private let settings = SettingsService(userDefaults: TestUserDefaults.make())
    private let permission = PermissionService(preflight: { false })

    @Test func historyLockRequiresApprovalAndHidesRecentCopies() async throws {
        let defaults = TestUserDefaults.make()
        let delegate = AppDelegate(
            defaults: defaults, permissionService: permission, hotkeyService: MockHotkeyService()
        ) { _ in try HistoryService(modelContainer: makeInMemoryModelContainer()) }
        let history = try #require(delegate.historyService)
        let service = delegate.settingsService
        let owner = OwnerAuthentication()
        service.makeAuthenticationContext = { owner }
        let preferences = HistoryPreferences(settingsService: service, historyService: history)
        #expect(!preferences.locked)
        owner.approved = true
        preferences.locked = true
        await waitUntil("履歴をロック") { preferences.locked }
        #expect(SettingsService(userDefaults: defaults).locksHistory)
        let menu = RecentCapturesView(settingsService: service, historyService: history, onShowHistory: {})
        let size = NSHostingView(rootView: menu).fittingSize
        history.addRecord(text: "非表示\n二行目\n三行目", languages: [])
        #expect(NSHostingView(rootView: menu).fittingSize == size)
        owner.approved = false
        delegate.showHistoryWindow()
        delegate.showHistoryWindow()
        await waitUntil("認証を拒否") { !service.authenticating }
        #expect(owner.requests == 2)
        #expect(delegate.historyWindow == nil)
        preferences.locked = false
        await waitUntil("設定変更も拒否") { !service.authenticating }
        #expect(preferences.locked)
        owner.approved = true
        delegate.showHistoryWindow()
        await waitUntil("認証後の表示") { delegate.historyWindow != nil }
        let list = try #require(delegate.historyWindow)
        list.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))
        #expect(delegate.historyWindow == nil)
        preferences.locked = false
        await waitUntil("認証後の解除") { !preferences.locked }
        #expect(!SettingsService(userDefaults: defaults).locksHistory)
        #expect(NSHostingView(rootView: menu).fittingSize.height > size.height)
    }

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
}

// MARK: - Liquid Glass

extension WindowLifecycleTests {
    private func blendsBehindWindow(_ view: NSView) -> Bool {
        if let effect = view as? NSVisualEffectView, effect.blendingMode == .behindWindow,
           effect.material == .underWindowBackground {
            return true
        }
        return view.subviews.contains { blendsBehindWindow($0) }
    }

    @Test func settingsShareTheTitleBarBackgroundUnlessOpacityIsRequired() async {
        // 実行環境が常に不透明表示でも、同じウィンドウで透過と解除の両方を検証する。
        let host = NSHostingView(rootView: WindowBackground(material: .standard, isSettingsWindow: true))
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 500, height: 400),
            styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = host
        let layout = window.contentLayoutRect
        for material in [ControlMaterial.standard, .glass, .standard, .opaque, .standard, .glass, .opaque] {
            window.appearance = NSAppearance(named: material == .opaque ? .darkAqua : .aqua)
            host.rootView = WindowBackground(material: material, isSettingsWindow: true)
            let shared = material != .opaque
            let glass = material == .glass
            await waitUntil("背景に合わせてタイトルバーの透過と区切り線を切り替える") {
                host.layoutSubtreeIfNeeded()
                return window.styleMask.contains(.fullSizeContentView)
                    && window.titlebarAppearsTransparent == shared
                    && window.titlebarSeparatorStyle == (shared ? .none : .automatic)
                    && window.isOpaque == !glass
                    && blendsBehindWindow(host) == glass
            }
            #expect(window.alphaValue == 1)
            #expect(window.backgroundColor.alphaComponent == (glass ? 0 : 1))
            #expect(window.contentLayoutRect == layout)
            #expect(window.standardWindowButton(.zoomButton)?.isEnabled == false)
            #expect(window.standardWindowButton(.miniaturizeButton)?.isEnabled == false)
        }
    }

    @Test func glassPreservesOnboardingStepAndContentArea() async throws {
        let welcome = OnboardingWindow(settingsService: settings, permissionService: permission)
        let window = welcome.window
        defer { window.close() }
        let host = try #require(window.contentView as? NSHostingView<OnboardingContainerView>)
        let layout = window.contentLayoutRect
        host.rootView.flow.advance()
        let workspace = NSWorkspace.shared
        let opaque = workspace.accessibilityDisplayShouldReduceTransparency
            || workspace.accessibilityDisplayShouldIncreaseContrast
        for enabled in [false, true, false] {
            settings.isLiquidGlassEnabled = enabled
            let glass = enabled && !opaque
            await waitUntil("初期設定の背景とタイトルバーに外観を反映") {
                host.layoutSubtreeIfNeeded()
                return window.styleMask.contains(.fullSizeContentView)
                    && window.titlebarAppearsTransparent == glass
                    && window.isOpaque == !glass
                    && blendsBehindWindow(host) == glass
            }
            #expect(window.contentLayoutRect == layout)
            #expect(host.rootView.flow.step == .permission)
            #expect(!settings.hasCompletedOnboarding)
        }
    }

    @Test func glassExtendsBehindHistoryTitleWithoutMovingContent() async throws {
        settings.appLanguage = .english
        let history = try HistoryService(modelContainer: makeInMemoryModelContainer())
        let list = HistoryWindow(settingsService: settings, historyService: history)
        let window = list.window
        defer { window.close() }
        let host = try #require(window.contentView)
        let workspace = NSWorkspace.shared
        let opaque = workspace.accessibilityDisplayShouldReduceTransparency
            || workspace.accessibilityDisplayShouldIncreaseContrast
        let layout = window.contentLayoutRect
        for enabled in [true, false, true] {
            settings.isLiquidGlassEnabled = enabled
            let glass = enabled && !opaque
            await waitUntil("履歴のタイトルバーに外観を反映") {
                host.layoutSubtreeIfNeeded()
                return window.styleMask.contains(.fullSizeContentView)
                    && window.titlebarAppearsTransparent == glass
                    && window.titlebarSeparatorStyle == (glass ? .none : .automatic)
                    && window.isOpaque == !glass
                    && blendsBehindWindow(host) == glass
            }
            #expect(window.alphaValue == 1)
            #expect(window.backgroundColor.alphaComponent == (glass ? 0 : 1))
            #expect(window.styleMask.contains([.titled, .closable, .resizable]))
            #expect(window.contentLayoutRect == layout)
            #expect(window.title == "OCR History")
        }
    }
}

// MARK: - Menu and application lifecycle

extension WindowLifecycleTests {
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
        let heightWithWarning = panel.frame.height
        delegate.menuNeedsUpdate(menu)
        #expect(delegate.permissionService.isScreenCapturePermitted)
        #expect(delegate.makeStatusItemIcon()?.accessibilityDescription == "SnapOCR")
        #expect(menu.items.first?.view === panel)
        #expect(panel.frame.height < heightWithWarning)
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
        let owner = OwnerAuthentication()
        owner.approved = true
        delegate.settingsService.makeAuthenticationContext = { owner }
        delegate.settingsService.changeHistoryLock(true)
        await waitUntil("ロック有効化時に既存の履歴を閉じる") { delegate.historyWindow == nil }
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
        delegate.settingsService.settingsPane = .history
        let tabs = SettingsView(
            permissionService: delegate.permissionService, settingsService: delegate.settingsService,
            loginItemService: delegate.loginItemService, historyService: delegate.historyService,
            onShowOnboarding: delegate.showOnboarding, onShowHistory: delegate.showHistoryWindow,
            updater: delegate.updateService.updater
        )
        #expect(tabs.panes == [.general, .ocr, .notifications, .updates])
        #expect(tabs.selection.wrappedValue == .general)
        #expect(NSHostingView(rootView: tabs).fittingSize == CGSize(width: 800, height: 600))
        #expect(delegate.settingsService.settingsPane == .history)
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
