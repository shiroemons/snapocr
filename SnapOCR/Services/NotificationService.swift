//
//  NotificationService.swift
//  SnapOCR
//

import AppKit
import os
@preconcurrency import UserNotifications

protocol NotificationDelivering: AnyObject {
    var delegate: (any UNUserNotificationCenterDelegate)? { get set }
    func requestAuthorization(options: UNAuthorizationOptions) async throws -> Bool
    func add(_ request: UNNotificationRequest) async throws
}

extension UNUserNotificationCenter: NotificationDelivering {}

/// 範囲選択でアプリが前面になっているので、デリゲートがないと通知のバナーが表示されない。
private final class ForegroundNotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _: UNUserNotificationCenter,
        willPresent _: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list]
    }
}

/// OCR完了時の通知を配信するサービス。
/// 設定に応じて通知センター・完了音・トーストの3種類の通知を発火する。
/// 失敗は設定に関係なくトーストで必ず表示する。
struct NotificationService: NotificationServiceProtocol {
    /// 通知を積み重ねず、機微情報を含み得る古い本文を通知センターに残さないよう固定の ID を使う。
    private static let requestID = "com.shiroemons.snapocr.ocrComplete"
    private static let previewLength = 100
    nonisolated private static let logger = Logger(category: "NotificationService")
    /// `UNUserNotificationCenter.delegate` は弱参照なので、ここで保持する。
    private static let foregroundPresenter = ForegroundNotificationPresenter()
    var toast: ToastWindow = .shared
    var center: any NotificationDelivering = UNUserNotificationCenter.current()
    var sound: @MainActor (String) -> Void = Self.playSound

    // MARK: - Notify

    func notifySuccess(text: String, settings: SettingsService) {
        if settings.isNotificationCenterEnabled {
            let body = Self.notificationBody(
                for: text,
                previewEnabled: settings.isNotificationPreviewEnabled,
                bundle: settings.localizationBundle
            )
            let request = Self.makeRequest(body: body, bundle: settings.localizationBundle)
            Task { await sendNotification(request) }
        }
        if settings.isCompletionSoundEnabled {
            sound(settings.completionSoundName)
        }
        if settings.isToastEnabled {
            toast.show(text: text, settings: settings)
        }
    }

    func notifyFailure(message: String, settings: SettingsService) {
        toast.showError(message: message, settings: settings)
    }

    // MARK: - Notification Center

    /// 通知の本文。OCR テキストは機微情報を含み得るので、プレビューが有効なときだけ載せる。
    static func notificationBody(for text: String, previewEnabled: Bool, bundle: Bundle) -> String {
        guard previewEnabled else {
            return String(
                localized: "Characters copied: \(text.count)",
                bundle: bundle,
                comment: "Notification body showing the number of copied characters"
            )
        }
        let preview = text.prefix(previewLength)
        return preview.endIndex == text.endIndex ? text : String(preview) + "…"
    }

    private static func makeRequest(body: String, bundle: Bundle) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = String(
            localized: "Text Copied",
            bundle: bundle,
            comment: "Notification title when OCR text is copied"
        )
        content.body = body
        content.sound = nil // Sound is handled separately

        return UNNotificationRequest(identifier: requestID, content: content, trigger: nil)
    }

    private func sendNotification(_ request: UNNotificationRequest) async {
        center.delegate = Self.foregroundPresenter
        // 許可の要求は、通知が初めて必要になるときまで遅らせる（既に判断済みならダイアログは出ない）
        do {
            guard try await center.requestAuthorization(options: [.alert]) else { return }
            try await center.add(request)
        } catch {
            Self.logger.error("Notification delivery failed: \(error.localizedDescription, privacy: .private)")
        }
    }

    /// システム設定で通知が拒否されているか。設定画面の案内に使う。
    static func isAuthorizationDenied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    // MARK: - Sound

    static func playSound(named name: String) {
        guard let systemSound = NSSound(named: NSSound.Name(name)) else {
            logger.warning("Sound not found: \(name)")
            return
        }
        systemSound.play()
    }
}
