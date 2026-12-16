import AppKit
import Observation
import os

@Observable
@MainActor
final class PermissionService: PermissionServiceProtocol {
    private static let logger = Logger(category: "PermissionService")

    private(set) var isScreenCapturePermitted = false
    private let preflight: () -> Bool
    private let requestAccess: () -> Bool
    private let openURL: (URL) -> Bool
    private var monitorTimer: Timer?

    convenience init(preflight: @escaping () -> Bool = CGPreflightScreenCaptureAccess) {
        self.init(requestAccess: CGRequestScreenCaptureAccess, openURL: NSWorkspace.shared.open, preflight: preflight)
    }

    init(
        requestAccess: @escaping () -> Bool,
        openURL: @escaping (URL) -> Bool,
        preflight: @escaping () -> Bool
    ) {
        self.requestAccess = requestAccess
        self.openURL = openURL
        self.preflight = preflight
    }

    isolated deinit {
        monitorTimer?.invalidate()
    }

    func checkPermission() {
        let newValue = preflight()
        if newValue != isScreenCapturePermitted {
            Self.logger.info("Screen capture permission changed: \(newValue, privacy: .public)")
            isScreenCapturePermitted = newValue
        }
    }

    /// OS のダイアログを出す。ユーザーの明示的な操作からだけ呼ぶ。
    func openSystemSettings() {
        _ = requestAccess()
        checkPermission()
        guard !isScreenCapturePermitted else { return }
        let settingsURLString =
            "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        guard let url = URL(string: settingsURLString), openURL(url) else {
            Self.logger.error("Unable to open screen recording settings")
            return
        }
    }

    /// Begins periodic permission checks every 2 seconds.
    func startMonitoring() {
        guard monitorTimer == nil else { return }
        checkPermission()
        monitorTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkPermission()
            }
        }
        Self.logger.info("Permission monitoring started")
    }

    /// Stops periodic permission checks and invalidates the timer.
    func stopMonitoring() {
        guard let monitorTimer else { return }
        monitorTimer.invalidate()
        self.monitorTimer = nil
        Self.logger.info("Permission monitoring stopped")
    }
}
