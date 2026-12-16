import AppKit
@testable import SnapOCR
import SwiftUI
import Testing

@MainActor
private final class TestMenuApplication: MenuApplication, UpdateChecking {
    var canCheckForUpdates = false
    private(set) var checks = 0
    private(set) var quitRequests = 0
    private(set) var aboutVersion: String?

    func checkForUpdates() { checks += 1 }
    func terminate(_: Any?) { quitRequests += 1 }
    func orderFrontStandardAboutPanel(options: [NSApplication.AboutPanelOptionKey: Any]) {
        aboutVersion = options[.version] as? String
    }
}

extension WindowLifecycleTests {
    @Test(arguments: [true, false])
    func menuLeavesTopAndBottomMarginsTransparent(glass: Bool) throws {
        let delegate = AppDelegate(
            defaults: TestUserDefaults.make(), permissionService: PermissionService { true },
            hotkeyService: MockHotkeyService()
        ) { _ in try HistoryService(modelContainer: makeInMemoryModelContainer()) }
        delegate.settingsService.isLiquidGlassEnabled = glass
        delegate.settingsService.isHistoryEnabled = false
        let menu = delegate.makeMenu()
        delegate.menuNeedsUpdate(menu)
        let panel = try #require(menu.items.first?.view as? NSHostingView<MenuBarPanelView>)
        let image = try #require(ImageRenderer(content: panel.rootView).cgImage)
        let bitmap = NSBitmapImageRep(cgImage: image)
        let center = bitmap.pixelsWide / 2
        for row in [1, bitmap.pixelsHigh - 2] {
            let color = try #require(bitmap.colorAt(x: center, y: row))
            #expect(color.alphaComponent == 0)
        }
    }

    @Test func menuInvokesCaptureUpdateAndQuitIndependently() async throws {
        let application = TestMenuApplication()
        var allowed = true
        var requests = 0
        var alerts: [String] = []
        let access = PermissionService(
            requestAccess: {
                requests += 1
                return false
            },
            openURL: { _ in true },
            preflight: { allowed }
        )
        let delegate = AppDelegate(
            defaults: TestUserDefaults.make(), permissionService: access,
            hotkeyService: MockHotkeyService(), toast: ToastWindow { _, title in alerts.append(title) }
        ) { _ in
            try HistoryService(modelContainer: makeInMemoryModelContainer())
        }
        defer { delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification)) }
        delegate.settingsService.appLanguage = .english
        let menu = delegate.makeMenu(application: application, updater: application)
        delegate.menuNeedsUpdate(menu)
        let host = try #require(menu.items.first?.view as? NSHostingView<MenuBarPanelView>)
        let panel = host.rootView
        panel.onCheckForUpdates()
        #expect(application.checks == 0)
        application.canCheckForUpdates = true
        panel.onCheckForUpdates()
        #expect(application.checks == 1)
        #expect(application.quitRequests == 0)
        // メニュー表示後の権限失効を再現し、テストから実画面を撮影しない。
        #expect(access.isScreenCapturePermitted)
        allowed = false
        panel.onCapture()
        await waitUntil("撮影直前に権限を再確認") { requests == 1 }
        #expect(!access.isScreenCapturePermitted)
        #expect(alerts == ["Screen recording permission is required."])
        panel.onQuit()
        #expect(application.quitRequests == 1)
        #expect(application.checks == 1)
    }

    @Test func menuDismissesBeforeOpeningPermissionsSettingsOrAbout() {
        var events: [String] = []
        let access = PermissionService(
            requestAccess: {
                events.append("request")
                return false
            },
            openURL: { _ in
                events.append("permissions")
                return true
            },
            preflight: { false }
        )
        let panel = MenuBarPanelView(
            permissionService: access, settingsService: SettingsService(userDefaults: TestUserDefaults.make()),
            historyService: nil, onCapture: {}, onDismissMenu: { events.append("dismiss") },
            onShowHistory: {}, onCheckForUpdates: {}, onQuit: {}
        )
        panel.openPermissions()
        #expect(events == ["dismiss", "request", "permissions"])
        let application = TestMenuApplication()
        let footer = MenuBarFooterView(
            settingsService: panel.settingsService, onDismissMenu: panel.onDismissMenu,
            onCheckForUpdates: {}, onQuit: {}, application: application
        )
        events.removeAll()
        let settingsAction = footer.windowAction { events.append("settings") }
        settingsAction()
        #expect(events == ["dismiss", "settings"])
        let about = footer.windowAction(footer.showAbout)
        #expect(application.aboutVersion == nil)
        about()
        #expect(events.last == "dismiss")
        #expect(application.aboutVersion?.isEmpty == true)
    }
}
