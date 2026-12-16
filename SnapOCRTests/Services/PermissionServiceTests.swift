import Foundation
@testable import SnapOCR
import Testing

@Suite("PermissionService Tests")
@MainActor
struct PermissionServiceTests {
    @Test func monitoringChecksOnceOnStartAndReflectsChanges() throws {
        var checks = 0
        var allowed = false
        let service = PermissionService {
            checks += 1
            return allowed
        }
        defer { service.stopMonitoring() }
        var timers: [Timer] = []
        service.startMonitoring { timers.append($0) }
        service.startMonitoring { timers.append($0) }
        #expect(timers.count == 1)
        #expect(checks == 1)
        #expect(!service.isScreenCapturePermitted)

        let timer = try #require(timers.first)
        #expect(timer.timeInterval == 2)
        allowed = true
        timer.fire()
        #expect(service.isScreenCapturePermitted)
        #expect(timer.isValid)
        #expect(checks == 2)

        service.stopMonitoring()
        #expect(!timer.isValid)
        allowed = false
        service.startMonitoring()
        #expect(!service.isScreenCapturePermitted)
        #expect(checks == 3)
    }

    @Test(arguments: [(true, true), (false, true), (false, false)])
    func settingsOnlyOpenIfAccessIsStillMissing(allowed: Bool, opens: Bool) {
        var requests = 0
        var pages: [String] = []
        let service = PermissionService(
            requestAccess: {
                requests += 1
                return allowed
            },
            openURL: { url in
                pages.append(url.absoluteString)
                return opens
            },
            preflight: { allowed && requests > 0 }
        )
        service.checkPermission()
        #expect(requests == 0)
        #expect(pages.isEmpty)
        service.openSystemSettings()
        #expect(service.isScreenCapturePermitted == allowed)
        #expect(requests == 1)
        let page = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        #expect(pages == (allowed ? [] : [page]))
    }
}
