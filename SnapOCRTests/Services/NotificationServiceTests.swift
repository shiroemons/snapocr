import AppKit
@testable import SnapOCR
import SwiftUI
import Testing
import UserNotifications

@Suite("NotificationService Tests")
@MainActor
struct NotificationServiceTests {
    private func previewBody(for text: String) -> String {
        NotificationService.notificationBody(for: text, previewEnabled: true, bundle: .main)
    }

    @Test func notificationAndSoundRespectIndependentSettings() throws {
        let settings = SettingsService(userDefaults: TestUserDefaults.make())
        settings.appLanguage = .english
        var requests: [UNNotificationRequest] = []
        var sounds: [String] = []
        let service = NotificationService(deliver: { requests.append($0) }, sound: { sounds.append($0) })
        service.notifySuccess(text: "Secret", settings: settings)
        let first = try #require(requests.first)
        #expect(first.content.title == "Text Copied")
        #expect(first.content.body == "Characters copied: 6")
        #expect(first.content.sound == nil)
        #expect(first.trigger == nil)
        settings.isNotificationPreviewEnabled = true
        settings.isCompletionSoundEnabled = false
        service.notifySuccess(text: "Preview", settings: settings)
        #expect(requests.last?.identifier == first.identifier)
        #expect(requests.last?.content.body == "Preview")
        settings.isNotificationCenterEnabled = false
        service.notifySuccess(text: "Hidden", settings: settings)
        #expect(requests.count == 2)
        #expect(sounds == [settings.completionSoundName])
    }

    @Test func toastReplacesErrorAndAnnouncesOnlyTitle() async throws {
        let settings = SettingsService(userDefaults: TestUserDefaults.make())
        settings.appLanguage = .english
        settings.isNotificationCenterEnabled = false
        settings.isCompletionSoundEnabled = false
        var announcements: [String] = []
        let toast = ToastWindow { _, title in announcements.append(title) }
        let service = NotificationService(toast: toast)
        service.notifyFailure(message: "Test error")
        let errorWindow = try #require(toast.window)
        let errorView = try #require(errorWindow.contentView as? NSHostingView<ToastContentView>)
        #expect(errorView.rootView.detail == nil)
        settings.isToastEnabled = true
        let expected = String(repeating: "👨‍👩‍👧", count: 500)
        service.notifySuccess(text: expected + "extra", settings: settings)
        let window = try #require(toast.window)
        let content = try #require(window.contentView as? NSHostingView<ToastContentView>)
        #expect(window !== errorWindow)
        #expect(window.ignoresMouseEvents)
        #expect(window.level == .floating)
        #expect(window.frame.height <= 200)
        #expect(content.rootView.detail == expected)
        #expect(announcements == ["Test error", "Copied to Clipboard"])
        await waitUntil("トーストが消える", timeout: .seconds(8)) { toast.window == nil }
    }

    @Test func bodyWithoutPreviewHidesTextAndShowsCharacterCount() throws {
        let body = NotificationService.notificationBody(
            for: "秘密のテキスト",
            previewEnabled: false,
            bundle: try localizationBundle(for: "en")
        )
        #expect(body == "Characters copied: 7")
    }

    @Test func previewAtLimitIsShownInFull() {
        let text = String(repeating: "あ", count: 100)
        #expect(previewBody(for: text) == text)
    }

    @Test func previewOverLimitIsCutAtLimit() {
        let text = String(repeating: "あ", count: 100) + "い"
        #expect(previewBody(for: text) == String(repeating: "あ", count: 100) + "…")
    }

    @Test func previewCountsCharactersNotCodeUnits() {
        // 結合文字を途中で切らないよう、Character 単位で 100 文字まで残す
        let family = "👨‍👩‍👧"
        let text = String(repeating: family, count: 101)
        #expect(previewBody(for: text) == String(repeating: family, count: 100) + "…")
    }
}
