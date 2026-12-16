import AppKit
@testable import SnapOCR
import SwiftUI
import Testing
import UserNotifications

@MainActor
private final class TestNotificationCenter: NotificationDelivering {
    weak var delegate: (any UNUserNotificationCenterDelegate)?
    var authorization: Result<Bool, CocoaError> = .success(true)
    var deliveryError: CocoaError?
    var options: [UNAuthorizationOptions] = []
    var requests: [UNNotificationRequest] = []

    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool {
        self.options.append(options)
        return try authorization.get()
    }

    func add(_ request: UNNotificationRequest) async throws {
        requests.append(request)
        if let deliveryError { throw deliveryError }
    }
}

extension WindowLifecycleTests {
    @Test func defaultToastAppearsWithoutTakingKeyboardFocus() throws {
        let toast = ToastWindow()
        let keyWindow = NSApp.keyWindow
        toast.showError(message: "SnapOCR Test", settings: SettingsService(userDefaults: TestUserDefaults.make()))
        let window = try #require(toast.window)
        defer { window.close() }
        #expect(window.isVisible)
        #expect(NSApp.keyWindow === keyWindow)
        #expect(window.ignoresMouseEvents)
    }
}

@Suite("NotificationService Tests")
@MainActor
struct NotificationServiceTests {
    @Test func settingsLinkTargetsNotificationPreferences() throws {
        let url = try #require(NotificationSettingsView.settingsURL)
        #expect(url.absoluteString == "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
    }

    @Test func previewPlaysSelectedSoundAndIgnoresMissingSound() throws {
        let settings = SettingsService(userDefaults: TestUserDefaults.make())
        let view = NotificationSettingsView(settingsService: settings)
        let sound = try #require(NSSound(named: "Glass"))
        try #require(NSSound(named: "Glass") === sound)
        let original = sound.volume
        defer {
            sound.stop()
            sound.volume = original
        }
        sound.volume = 0
        settings.completionSoundName = "Glass"
        view.previewSound()
        #expect(sound.isPlaying)
        sound.stop()
        settings.completionSoundName = "SnapOCR-Unknown-Sound"
        view.previewSound()
        #expect(!sound.isPlaying)
    }

    @Test func foregroundNotificationShowsBannerAndListWithoutSystemSound() async throws {
        let center = TestNotificationCenter()
        let settings = SettingsService(userDefaults: TestUserDefaults.make())
        settings.isCompletionSoundEnabled = false
        NotificationService(center: center).notifySuccess(text: "Preview", settings: settings)
        await waitUntil("通知リクエストの作成") { !center.requests.isEmpty }
        let request = try #require(center.requests.first)
        // OS へ配信せず、NSSecureCoding で実際のリクエストを通知として復元する。
        let archive = NSKeyedArchiver(requiringSecureCoding: true)
        archive.encode(request, forKey: "request")
        archive.encode(Date.now, forKey: "date")
        let decoder = try NSKeyedUnarchiver(forReadingFrom: archive.encodedData)
        defer { decoder.finishDecoding() }
        let notification = try #require(UNNotification(coder: decoder))
        #expect(notification.request.identifier == request.identifier)
        let present = try #require(center.delegate?.userNotificationCenter(_:willPresent:withCompletionHandler:))
        let options = await withCheckedContinuation { continuation in
            present(.current(), notification) { continuation.resume(returning: $0) }
        }
        #expect(options == [.banner, .list])
    }

    private func previewBody(for text: String) -> String {
        NotificationService.notificationBody(for: text, previewEnabled: true, bundle: .main)
    }

    @Test func notificationAndSoundRespectIndependentSettings() async throws {
        let settings = SettingsService(userDefaults: TestUserDefaults.make())
        settings.appLanguage = .english
        let center = TestNotificationCenter()
        var sounds: [String] = []
        let service = NotificationService(center: center, sound: { sounds.append($0) })
        service.notifySuccess(text: "Secret", settings: settings)
        await waitUntil("通知を配信") { center.requests.count == 1 }
        let first = try #require(center.requests.first)
        #expect(center.delegate != nil)
        #expect(center.options == [[.alert]])
        #expect(first.content.title == "Text Copied")
        #expect(first.content.body == "Characters copied: 6")
        #expect(first.content.sound == nil)
        #expect(first.trigger == nil)
        settings.isNotificationPreviewEnabled = true
        settings.isCompletionSoundEnabled = false
        service.notifySuccess(text: "Preview", settings: settings)
        await waitUntil("プレビューを配信") { center.requests.count == 2 }
        #expect(center.requests.last?.identifier == first.identifier)
        #expect(center.requests.last?.content.body == "Preview")
        settings.isNotificationCenterEnabled = false
        service.notifySuccess(text: "Hidden", settings: settings)
        #expect(center.requests.count == 2)
        #expect(sounds == [settings.completionSoundName])
    }

    @Test func deniedOrFailedAuthorizationDoesNotDeliverAndRetryCanSucceed() async {
        let settings = SettingsService(userDefaults: TestUserDefaults.make())
        settings.isCompletionSoundEnabled = false
        let center = TestNotificationCenter()
        let service = NotificationService(center: center)
        center.authorization = .success(false)
        service.notifySuccess(text: "Denied", settings: settings)
        await waitUntil("権限拒否") { center.options.count == 1 }
        center.authorization = .failure(CocoaError(.userCancelled))
        service.notifySuccess(text: "Unavailable", settings: settings)
        await waitUntil("権限要求失敗") { center.options.count == 2 }
        #expect(center.requests.isEmpty)
        center.authorization = .success(true)
        center.deliveryError = CocoaError(.userCancelled)
        service.notifySuccess(text: "Failed", settings: settings)
        await waitUntil("配信失敗") { center.requests.count == 1 }
        center.deliveryError = nil
        settings.isNotificationPreviewEnabled = true
        service.notifySuccess(text: "Recovery", settings: settings)
        await waitUntil("再配信") { center.requests.count == 2 }
        #expect(center.requests.last?.content.body == "Recovery")
    }

    @Test func toastReplacesErrorAndAnnouncesOnlyTitle() async throws {
        let settings = SettingsService(userDefaults: TestUserDefaults.make())
        settings.appLanguage = .english
        settings.isNotificationCenterEnabled = false
        settings.isCompletionSoundEnabled = false
        var announcements: [String] = []
        let toast = ToastWindow { _, title in announcements.append(title) }
        let service = NotificationService(toast: toast)
        settings.isLiquidGlassEnabled = false
        service.notifyFailure(message: "Test error", settings: settings)
        let errorWindow = try #require(toast.window)
        let errorView = try #require(errorWindow.contentView as? NSHostingView<ToastContentView>)
        #expect(errorView.rootView.detail == nil)
        #expect(errorView.rootView.settings === settings)
        settings.isLiquidGlassEnabled = true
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
        #expect(content.rootView.settings === settings)
        #expect(announcements == ["Test error", "Copied to Clipboard"])
        // 表示時間に加えて、メインアクターの実行待ちとフェード完了までを含める。
        await waitUntil("トーストが消える", timeout: .seconds(15)) { toast.window == nil }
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
