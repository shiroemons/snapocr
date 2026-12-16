import AppKit
@testable import SnapOCR
import Testing

@Suite("Window lifecycle")
@MainActor
struct WindowLifecycleTests {
    private let settings = SettingsService(userDefaults: TestUserDefaults.make())
    private let permission = PermissionService(preflight: { false })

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
        let delegate = AppDelegate(defaults: TestUserDefaults.make(), permissionService: PermissionService { true })
        delegate.settingsService.appLanguage = .japanese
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
}
