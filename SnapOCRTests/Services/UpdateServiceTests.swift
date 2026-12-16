//
//  UpdateServiceTests.swift
//  SnapOCRTests
//

import Foundation
import SwiftUI
import Testing

@testable import SnapOCR

@Suite("UpdateService Tests")
@MainActor
struct UpdateServiceTests {
    private final class Preferences {
        var checks = false
        var interval: TimeInterval = 3600
        var downloads = false
    }

    @Test func updateBindingsReadChangesAndWriteOnlyTheirOwnSetting() {
        let preferences = Preferences()
        let checks = UpdateSettingsView.preference(preferences, \.checks)
        let interval = UpdateSettingsView.preference(preferences, \.interval)
        let downloads = UpdateSettingsView.preference(preferences, \.downloads)
        #expect(!checks.wrappedValue)
        checks.wrappedValue = true
        interval.wrappedValue = 86400
        #expect(preferences.checks)
        #expect(preferences.interval == 86400)
        #expect(!preferences.downloads)
        downloads.wrappedValue = true
        #expect(preferences.downloads)
        preferences.interval = 604800
        #expect(interval.wrappedValue == 604800)
    }

    @Test(arguments: [false, true], [false, true])
    func installationRequiresBothAutomaticChecksAndApproval(checks: Bool, allowed: Bool) {
        #expect(UpdateSettingsView.canInstallAutomatically(checks: checks, allowed: allowed) == (checks && allowed))
    }

    private var appBundle: Bundle { Bundle(for: AppDelegate.self) }

    @Test func appcastURLIsConfigured() {
        let url = appBundle.object(forInfoDictionaryKey: "SUFeedURL") as? String
        #expect(url == "https://xn--xckxf.jp/appcast/snapocr/appcast.xml")
    }

    /// 更新の署名検証に使う鍵。欠けると Sparkle は更新を検証できない。
    @Test func publicEdKeyIsAnEd25519Key() throws {
        let key = try #require(appBundle.object(forInfoDictionaryKey: "SUPublicEDKey") as? String)
        let decoded = try #require(Data(base64Encoded: key))
        #expect(decoded.count == 32)
    }

    /// サンドボックス内からの更新と、展開前の署名検証を有効にする Sparkle の設定。
    @Test(arguments: ["SUEnableInstallerLauncherService", "SUVerifyUpdateBeforeExtraction", "SURequireSignedFeed"])
    func sparkleOptionIsEnabled(key: String) {
        #expect(appBundle.object(forInfoDictionaryKey: key) as? Bool == true)
    }

    @Test func installerPackagesAreDisabled() {
        #expect(appBundle.object(forInfoDictionaryKey: "SUAllowsPackageUpdates") as? Bool == false)
    }
}
