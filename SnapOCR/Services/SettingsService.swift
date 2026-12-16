//
//  SettingsService.swift
//  SnapOCR
//

import Carbon.HIToolbox
import Foundation
import LocalAuthentication
import Observation

enum AppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: Self { self }

    func displayName(bundle: Bundle) -> String {
        switch self {
        case .system:
            String(localized: "System", bundle: bundle, comment: "Appearance mode that follows system setting")
        case .light:
            String(localized: "Light", bundle: bundle, comment: "Light appearance mode")
        case .dark:
            String(localized: "Dark", bundle: bundle, comment: "Dark appearance mode")
        }
    }
}

enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case japanese = "ja"
    case english = "en"

    var id: Self { self }

    func resolvedCode(preferred: String?) -> String {
        switch self {
        case .system: preferred?.hasPrefix("ja") == true ? "ja" : "en"
        case .japanese, .english: rawValue
        }
    }

    /// `.system` is localized; language names use their native form.
    func displayName(bundle: Bundle) -> String {
        switch self {
        case .system:
            String(localized: "System", bundle: bundle, comment: "Language mode that follows system setting")
        case .japanese: "日本語"
        case .english: "English"
        }
    }
}

@Observable
@MainActor
final class SettingsService {
    private enum Keys {
        static let appearanceMode = "appearanceMode"
        static let settingsPane = "settingsPane"
        static let isLiquidGlassEnabled = "isLiquidGlassEnabled"
        static let hotkeyKeyCode = "hotkeyKeyCode"
        static let hotkeyModifiers = "hotkeyModifiers"
        static let ocrLanguages = "ocrLanguages"
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let isNotificationCenterEnabled = "isNotificationCenterEnabled"
        static let isNotificationPreviewEnabled = "isNotificationPreviewEnabled"
        static let isCompletionSoundEnabled = "isCompletionSoundEnabled"
        static let completionSoundName = "completionSoundName"
        static let isToastEnabled = "isToastEnabled"
        static let clearsClipboard = "clearsClipboard"
        static let isHistoryEnabled = "isHistoryEnabled"
        static let locksHistory = "locksHistory"
        static let maxHistoryCount = "maxHistoryCount"
        static let appLanguage = "appLanguage"
    }

    static let defaultHotkeyKeyCode = UInt32(kVK_ANSI_O)
    static let defaultHotkeyModifiers: UInt32 = UInt32(controlKey) | UInt32(shiftKey)
    private let defaults: UserDefaults

    // MARK: - Appearance Settings

    var appearanceMode: AppearanceMode = .system {
        didSet { defaults.set(appearanceMode.rawValue, forKey: Keys.appearanceMode) }
    }

    var settingsPane: SettingsPane = .general {
        didSet { defaults.set(settingsPane.rawValue, forKey: Keys.settingsPane) }
    }

    var isLiquidGlassEnabled = true {
        didSet { defaults.set(isLiquidGlassEnabled, forKey: Keys.isLiquidGlassEnabled) }
    }

    var appLanguage: AppLanguage = .system {
        didSet {
            defaults.set(appLanguage.rawValue, forKey: Keys.appLanguage)
            localizationBundle = resolveLocalizationBundle()
        }
    }

    private(set) var localizationBundle: Bundle = .main

    /// 日付などの書式に使うロケール。表示言語に揃える。
    var locale: Locale { Locale(identifier: resolvedLanguageCode) }

    private var resolvedLanguageCode: String {
        appLanguage.resolvedCode(preferred: Locale.preferredLanguages.first)
    }

    func resolveLocalizationBundle(in resources: Bundle = .main) -> Bundle {
        if let path = resources.path(forResource: resolvedLanguageCode, ofType: "lproj"),
           let bundle = Bundle(path: path) {
            return bundle
        }
        return resources
    }

    var hotkeyKeyCode: UInt32 = SettingsService.defaultHotkeyKeyCode {
        didSet { defaults.set(Int(hotkeyKeyCode), forKey: Keys.hotkeyKeyCode) }
    }

    var hotkeyModifiers: UInt32 = SettingsService.defaultHotkeyModifiers {
        didSet { defaults.set(Int(hotkeyModifiers), forKey: Keys.hotkeyModifiers) }
    }

    /// ホットキーの記録中かどうか（永続化しない）。
    /// 記録中は現在のキーの登録を外し、同じキーも記録できるようにする。
    var isRecordingHotkey = false

    var hotkeyDisplayString: String {
        KeyCodeMapping.displayString(
            keyCode: hotkeyKeyCode,
            modifiers: hotkeyModifiers,
            bundle: localizationBundle
        )
    }

    var ocrLanguages: [String] = OCRLanguageDefinition.defaultLanguageCodes {
        didSet {
            guard !ocrLanguages.isEmpty else { ocrLanguages = OCRLanguageDefinition.defaultLanguageCodes; return }
            defaults.set(ocrLanguages, forKey: Keys.ocrLanguages)
        }
    }

    var hasCompletedOnboarding: Bool = false {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding) }
    }

    var shouldShowOnboarding: Bool {
        !hasCompletedOnboarding
    }

    // MARK: - Notification Settings

    var isNotificationCenterEnabled: Bool = true {
        didSet { defaults.set(isNotificationCenterEnabled, forKey: Keys.isNotificationCenterEnabled) }
    }

    /// 通知本文に OCR テキストの先頭を載せるか。機微情報が画面共有や通知履歴に残るので既定はオフ。
    var isNotificationPreviewEnabled: Bool = false {
        didSet { defaults.set(isNotificationPreviewEnabled, forKey: Keys.isNotificationPreviewEnabled) }
    }

    var isCompletionSoundEnabled: Bool = true {
        didSet { defaults.set(isCompletionSoundEnabled, forKey: Keys.isCompletionSoundEnabled) }
    }

    var completionSoundName: String = "Tink" {
        didSet { defaults.set(completionSoundName, forKey: Keys.completionSoundName) }
    }

    var isToastEnabled: Bool = false {
        didSet { defaults.set(isToastEnabled, forKey: Keys.isToastEnabled) }
    }

    var clearsClipboard = false {
        didSet { defaults.set(clearsClipboard, forKey: Keys.clearsClipboard) }
    }

    var clipboardLifetime: Duration? { clearsClipboard ? .seconds(60) : nil }

    // MARK: - History Settings

    @ObservationIgnored var makeAuthenticationContext: () -> LAContext = LAContext.init
    private var authenticationContext: LAContext?
    var authenticating: Bool { authenticationContext != nil }
    private(set) var locksHistory = false {
        didSet { defaults.set(locksHistory, forKey: Keys.locksHistory) }
    }

    func changeHistoryLock(_ enabled: Bool) {
        authenticateHistory { self.locksHistory = enabled }
    }

    func authenticateHistory(_ action: @escaping @MainActor () -> Void) {
        guard !authenticating else { return }
        let reason = String(localized: "Access OCR history", bundle: localizationBundle)
        let context = makeAuthenticationContext()
        authenticationContext = context
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, _ in
            Task { @MainActor in
                self.authenticationContext?.invalidate()
                self.authenticationContext = nil
                if success { action() }
            }
        }
    }

    var isHistoryEnabled: Bool = true {
        didSet { defaults.set(isHistoryEnabled, forKey: Keys.isHistoryEnabled) }
    }

    var maxHistoryCount: Int = 100 {
        didSet {
            let clamped = max(1, min(10000, maxHistoryCount))
            if maxHistoryCount != clamped {
                maxHistoryCount = clamped
            } else {
                defaults.set(maxHistoryCount, forKey: Keys.maxHistoryCount)
            }
        }
    }

    init(userDefaults: UserDefaults = .standard) {
        self.defaults = userDefaults
        // 復元はメソッド経由の代入なので didSet が発火し、値の検証と再保存が走る。
        // 不正な保存値（範囲外の件数、空の言語リスト）の補正はこの発火に依存している。
        restoreAppearanceSettings()
        restoreHotkeySettings()
        restoreOCRLanguages()
        restoreFeatureSettings()
    }

    private func restoreAppearanceSettings() {
        if let rawValue = defaults.string(forKey: Keys.settingsPane),
           let pane = SettingsPane(rawValue: rawValue) {
            settingsPane = pane
        }
        restore(\.isLiquidGlassEnabled, forKey: Keys.isLiquidGlassEnabled)
        if let rawValue = defaults.string(forKey: Keys.appearanceMode),
           let mode = AppearanceMode(rawValue: rawValue) {
            appearanceMode = mode
        }
        if let rawValue = defaults.string(forKey: Keys.appLanguage),
           let language = AppLanguage(rawValue: rawValue) {
            appLanguage = language
        } else {
            localizationBundle = resolveLocalizationBundle()
        }
    }

    private func restoreHotkeySettings() {
        let storedKeyCode = defaults.object(forKey: Keys.hotkeyKeyCode) as? Int ?? Int(Self.defaultHotkeyKeyCode)
        let storedModifiers = defaults.object(forKey: Keys.hotkeyModifiers) as? Int ?? Int(Self.defaultHotkeyModifiers)
        // 記録時と同じ規則で検証する。通過しない値は登録も表示もできないので既定のキーを使う
        guard let keyCode = UInt32(exactly: storedKeyCode),
              let modifiers = UInt32(exactly: storedModifiers),
              KeyCodeMapping.isValidHotkey(keyCode: keyCode, modifiers: modifiers) else { return }
        hotkeyKeyCode = keyCode
        hotkeyModifiers = modifiers
    }

    private func restoreOCRLanguages() {
        guard let languages = defaults.stringArray(forKey: Keys.ocrLanguages) else { return }
        var remainingCodes = Set(OCRLanguageDefinition.allLanguages.map(\.code))
        ocrLanguages = languages.filter { remainingCodes.remove($0) != nil }
    }

    private func restoreFeatureSettings() {
        restore(\.hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding)
        restore(\.isNotificationCenterEnabled, forKey: Keys.isNotificationCenterEnabled)
        restore(\.isNotificationPreviewEnabled, forKey: Keys.isNotificationPreviewEnabled)
        restore(\.isCompletionSoundEnabled, forKey: Keys.isCompletionSoundEnabled)
        restore(\.completionSoundName, forKey: Keys.completionSoundName)
        restore(\.isToastEnabled, forKey: Keys.isToastEnabled)
        restore(\.clearsClipboard, forKey: Keys.clearsClipboard)
        restore(\.isHistoryEnabled, forKey: Keys.isHistoryEnabled)
        restore(\.locksHistory, forKey: Keys.locksHistory)
        restore(\.maxHistoryCount, forKey: Keys.maxHistoryCount)
    }

    private func restore<Value>(_ keyPath: ReferenceWritableKeyPath<SettingsService, Value>, forKey key: String) {
        if let value = defaults.object(forKey: key) as? Value {
            self[keyPath: keyPath] = value
        }
    }
}
