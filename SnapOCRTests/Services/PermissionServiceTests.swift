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
}
