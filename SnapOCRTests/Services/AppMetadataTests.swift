import Foundation
import os
@testable import SnapOCR
import Testing

@MainActor
struct AppMetadataTests {
    @Test func usesAppIdentityAndVersionWithoutLocalizingThem() throws {
        let bundle = Bundle.main
        let version = try #require(bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
        #expect(MenuBarFooterView.versionLabel(in: bundle) == "v\(version)")
        #expect(Logger.subsystem(for: bundle) == bundle.bundleIdentifier)
    }

    @Test func missingMetadataKeepsVersionPlaceholderAndDefaultLogSubsystem() throws {
        let resources = try localizationBundle(for: "en")
        #expect(MenuBarFooterView.versionLabel(in: resources) == "v–")
        #expect(Logger.subsystem(for: resources) == "com.shiroemons.snapocr")
    }
}
