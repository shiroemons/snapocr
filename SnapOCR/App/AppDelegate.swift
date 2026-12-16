//
//  AppDelegate.swift
//  SnapOCR
//

import AppKit
import Observation
import os
import SwiftData
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let logger = Logger(category: "AppDelegate")
    /// テストホストとして起動されたときは、権限の要求やホットキー登録など実環境に触れる処理を行わない。
    private let isTestHost: Bool

    private(set) var statusItem: NSStatusItem?
    let permissionService: PermissionService
    private let hotkeyService: any HotkeyServiceProtocol
    private let toast: ToastWindow
    private let loadHistory: (ModelConfiguration) throws -> HistoryService
    private let defaults: UserDefaults
    private(set) lazy var settingsService = SettingsService(userDefaults: defaults)
    let loginItemService = LoginItemService()
    private(set) lazy var updateService = UpdateService()
    private(set) lazy var historyService = makeHistoryService()
    private var isHistoryPersistent = true

    override convenience init() {
        self.init(
            defaults: .standard,
            permissionService: PermissionService(),
            hotkeyService: HotkeyService(),
            isTestHost: ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil,
            loadHistory: HistoryService.init(configuration:)
        )
    }

    init(
        defaults: UserDefaults,
        permissionService: PermissionService,
        hotkeyService: any HotkeyServiceProtocol,
        toast: ToastWindow = .shared,
        isTestHost: Bool = false,
        loadHistory: @escaping (ModelConfiguration) throws -> HistoryService
    ) {
        self.defaults = defaults
        self.permissionService = permissionService
        self.hotkeyService = hotkeyService
        self.toast = toast
        self.isTestHost = isTestHost
        self.loadHistory = loadHistory
        super.init()
    }

    private func makeHistoryService() -> HistoryService? {
        if !isTestHost {
            do {
                return try loadHistory(ModelConfiguration())
            } catch {
                Self.logger.error("History unavailable: \(error.localizedDescription, privacy: .private)")
                isHistoryPersistent = false
            }
        }
        do {
            return try loadHistory(ModelConfiguration(isStoredInMemoryOnly: true))
        } catch {
            Self.logger.error("In-memory history unavailable: \(error.localizedDescription, privacy: .private)")
            return nil
        }
    }
    private lazy var viewModel = AppViewModel(
        permissionService: permissionService,
        hotkeyService: hotkeyService,
        settingsService: settingsService,
        historyService: historyService,
        notificationService: NotificationService(toast: toast)
    )
    private var observationTasks: [Task<Void, Never>] = []
    private(set) var onboardingWindow: OnboardingWindow?
    private(set) var historyWindow: HistoryWindow?

    func applicationDidFinishLaunching(_: Notification) {
        guard !isTestHost else { return }

        setupMenuBar()
        viewModel.setup()
        applyAppearance(settingsService.appearanceMode)
        startObservingSettings()
        updateService.startUpdater()
        reportHistoryStoreFailureIfNeeded()

        // 権限が未付与なら、前回スキップしていても次回起動時に再表示する
        if settingsService.shouldShowOnboarding || !permissionService.isScreenCapturePermitted {
            showOnboarding()
        }
    }

    /// システム設定で権限を変更して戻ってきたときに、表示を実際の状態へ合わせる。
    func applicationDidBecomeActive(_: Notification) {
        guard !isTestHost else { return }
        permissionService.checkPermission()
        loginItemService.refresh()
    }

    func applicationWillTerminate(_: Notification) {
        guard !isTestHost else { return }
        observationTasks.forEach { $0.cancel() }
        permissionService.stopMonitoring()
        viewModel.teardown()
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
    }

    private func reportHistoryStoreFailureIfNeeded() {
        guard !isHistoryPersistent else { return }
        guard historyService != nil else {
            toast.showError(message: String(
                localized: "History is unavailable. New captures will not be saved.",
                bundle: settingsService.localizationBundle,
                comment: "Error when neither persistent nor in-memory history can be opened"
            ), settings: settingsService)
            return
        }
        toast.showError(message: String(
            localized: "History could not be loaded. New captures will be lost when you quit.",
            bundle: settingsService.localizationBundle,
            comment: "Error message when the history store cannot be opened"
        ), settings: settingsService)
    }

    // MARK: - Onboarding Window

    func showOnboarding() {
        if let existing = onboardingWindow {
            existing.bringToFront()
            return
        }
        let window = OnboardingWindow(settingsService: settingsService, permissionService: permissionService)
        window.onDismiss = { [weak self] in
            self?.onboardingWindow = nil
        }
        onboardingWindow = window
        window.bringToFront()
    }

    // MARK: - Menu Bar Setup

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(
            withLength: NSStatusItem.squareLength
        )
        statusItem?.menu = makeMenu()
    }

    func makeMenu(
        application: any MenuApplication = NSApplication.shared,
        updater: (any UpdateChecking)? = nil
    ) -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self

        let checker = updater ?? updateService.updater
        let item = NSMenuItem()
        let panelView = MenuBarPanelView(
            permissionService: permissionService,
            settingsService: settingsService,
            historyService: historyService,
            onCapture: { [weak self] in
                self?.closeMenu()
                self?.viewModel.startCapture()
            },
            onDismissMenu: { [weak self] in
                self?.closeMenu()
            },
            onShowHistory: { [weak self] in
                self?.closeMenu()
                self?.showHistoryWindow()
            },
            onCheckForUpdates: { [weak self] in
                self?.closeMenu()
                checker.checkIfAvailable()
            },
            onQuit: {
                application.terminate(nil)
            },
            application: application
        )
        let view = NSHostingView(rootView: panelView)
        fitPanelToContent(view)
        item.view = view
        menu.addItem(item)

        return menu
    }

    private func closeMenu() {
        statusItem?.menu?.cancelTracking()
    }

    private func fitPanelToContent(_ view: NSView) {
        view.frame = CGRect(x: 0, y: 0, width: MenuBarPanelView.panelWidth, height: view.fittingSize.height)
    }

    // MARK: - History Window

    func showHistoryWindow() {
        if settingsService.locksHistory {
            settingsService.authenticateHistory(presentHistory)
        } else {
            presentHistory()
        }
    }

    private func presentHistory() {
        guard let historyService else { return }
        if let existing = historyWindow {
            existing.bringToFront()
            return
        }
        let window = HistoryWindow(settingsService: settingsService, historyService: historyService)
        window.onDismiss = { [weak self] in
            self?.historyWindow = nil
        }
        historyWindow = window
        window.bringToFront()
    }

    // MARK: - Status Item Icon

    func makeStatusItemIcon(symbolName: String = "text.viewfinder") -> NSImage? {
        if permissionService.isScreenCapturePermitted {
            return NSImage(
                systemSymbolName: symbolName,
                accessibilityDescription: String(
                    localized: "SnapOCR",
                    bundle: settingsService.localizationBundle,
                    comment: "Accessibility description for menu bar icon"
                )
            )
        }
        return makeWarningBadgedIcon(symbolName: symbolName)
    }

    private func makeWarningBadgedIcon(symbolName: String) -> NSImage? {
        guard let size = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?.size else {
            return nil
        }

        // 描画ハンドラは任意のスレッドで呼ばれ得るので、MainActor に依存せず中で画像を作る
        let composited = NSImage(size: size, flipped: false) { @Sendable rect in
            // テンプレート画像を非テンプレート画像へ描くと黒のままになり、暗いメニューバーで見えない
            let configuration = NSImage.SymbolConfiguration(paletteColors: [.labelColor])
            NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration)?
                .draw(in: rect)

            let dotDiameter: CGFloat = 7
            let dotRect = CGRect(
                x: rect.maxX - dotDiameter,
                y: rect.minY,
                width: dotDiameter,
                height: dotDiameter
            )
            NSColor.systemOrange.setFill()
            let dotPath = NSBezierPath(ovalIn: dotRect)
            dotPath.fill()

            return true
        }
        composited.accessibilityDescription = String(
            localized: "SnapOCR: screen recording permission required",
            bundle: settingsService.localizationBundle,
            comment: "Accessibility description for menu bar icon when screen recording permission is missing"
        )
        return composited
    }

    // MARK: - Settings Observation

    private func startObservingSettings() {
        let settings = settingsService
        let permission = permissionService
        observationTasks = [
            Task { [weak self] in
                for await locked in Observations({ settings.locksHistory }) where locked {
                    self?.historyWindow?.window.close()
                }
            },
            Task { [weak self] in
                for await mode in Observations({ settings.appearanceMode }) {
                    self?.applyAppearance(mode)
                }
            },
            Task { [weak self] in
                // アイコンの読み上げ文は言語に、形は権限の状態に依存する
                for await _ in Observations({ (settings.appLanguage, permission.isScreenCapturePermitted) }) {
                    self?.statusItem?.button?.image = self?.makeStatusItemIcon()
                }
            }
        ]
    }

    private func applyAppearance(_ mode: AppearanceMode) {
        NSApplication.shared.appearance = switch mode {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

// MARK: - NSMenuDelegate

extension AppDelegate: NSMenuDelegate {
    // メニューの高さが確定する前に、権限バナーの有無を反映する。
    func menuNeedsUpdate(_ menu: NSMenu) {
        permissionService.checkPermission()

        if let panelItem = menu.items.first, let hostingView = panelItem.view {
            hostingView.layoutSubtreeIfNeeded()
            fitPanelToContent(hostingView)
            panelItem.view = hostingView
        }
    }
}
