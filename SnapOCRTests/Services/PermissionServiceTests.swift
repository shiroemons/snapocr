import Foundation
@testable import SnapOCR
import Testing

@Suite("PermissionService Tests")
@MainActor
struct PermissionServiceTests {
    @Test func monitoringChecksOnceOnStartAndReflectsChanges() async {
        var checks = 0
        let service = PermissionService {
            checks += 1
            return checks == 2
        }
        defer { service.stopMonitoring() }
        service.startMonitoring()
        service.startMonitoring()
        #expect(checks == 1)
        #expect(!service.isScreenCapturePermitted)

        await waitUntil("権限が付与される") { service.isScreenCapturePermitted }
        service.stopMonitoring()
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
