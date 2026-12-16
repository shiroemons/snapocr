import AppKit
@preconcurrency import ScreenCaptureKit
@testable import SnapOCR
import Testing

private enum OwnContent: CaptureContentSource {
    static var current: SCShareableContent {
        get async throws { try await SCShareableContent.currentProcess }
    }
}

@Suite("CaptureService Tests")
@MainActor
struct CaptureServiceTests {
    private typealias Geometry = CaptureService.Geometry

    private let screen = CGSize(width: 1920, height: 1080)

    @Test func cancelledCaptureStopsBeforeRequestingPermission() async {
        let task = Task { @MainActor in
            try await CaptureService().captureRegion(
                CGRect(x: 0, y: 0, width: 10, height: 10), displayID: 0, screenSize: screen, scaleFactor: 1
            )
        }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}

// 実際に ScreenCaptureKit を使う処理と、ウィンドウ操作・画像認識を同時に走らせない。
extension WindowLifecycleTests {
    @Test func disconnectedDisplayStopsBeforeCapture() async {
        let service = CaptureService(source: OwnContent.self) { _, _ in
            Issue.record("切断されたディスプレイの撮影を開始した")
            throw CancellationError()
        }
        await #expect(throws: CaptureError.noDisplay) {
            try await service.captureRegion(
                CGRect(x: 0, y: 0, width: 10, height: 10), displayID: 0,
                screenSize: CGSize(width: 100, height: 100), scaleFactor: 1
            )
        }
    }

    @Test func displayCaptureExcludesFloatingOverlayAndUsesSelectedPixels() async throws {
        let screen = try #require(NSScreen.main)
        let displayID = try #require(screen.cgDirectDisplayID)
        let window = SelectionOverlayWindow(screen: screen)
        defer { window.dismiss() }
        window.orderFrontRegardless()
        let overlayID = CGWindowID(window.windowNumber)
        let content = try await OwnContent.current
        #expect(content.windows.contains { $0.windowID == overlayID })
        // ディスプレイ全体を対象とするフィルタは、画素を読み出す手前で検査する。
        let service = CaptureService(source: OwnContent.self) { filter, geometry in
            #expect(filter.includedDisplays.map(\.displayID) == [displayID])
            #expect(!filter.includedWindows.contains { $0.windowID == overlayID })
            #expect(geometry.sourceRect == CGRect(x: 10, y: 60, width: 40, height: 20))
            #expect(geometry.pixelWidth == 80)
            #expect(geometry.pixelHeight == 40)
            throw CancellationError()
        }
        await #expect(throws: CancellationError.self) {
            try await service.captureRegion(
                CGRect(x: 10, y: 20, width: 40, height: 20), displayID: displayID,
                screenSize: CGSize(width: 100, height: 100), scaleFactor: 2
            )
        }
    }

    @Test func recognizesOnlyTheTestWindowUsingScreenCaptureKit() async throws {
        let frame = CGRect(x: 0, y: 0, width: 480, height: 130)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.hasShadow = false
        window.backgroundColor = .white
        window.ignoresMouseEvents = true
        let label = NSTextField(labelWithString: "Hello World")
        label.font = .systemFont(ofSize: 50)
        label.textColor = .black
        label.frame = CGRect(x: 60, y: 30, width: 360, height: 70)
        window.contentView?.addSubview(label)
        window.center()
        window.orderFrontRegardless()
        window.display()
        // isVisible は描画が WindowServer に反映される前にも true になる。
        await waitUntil("撮影用ウィンドウの表示") { window.occlusionState.contains(.visible) }

        // テスト用ウィンドウだけを指定し、デスクトップや他のアプリはキャプチャしない。
        let content = try await SCShareableContent.currentProcess
        let source = try #require(content.windows.first { candidate in
            candidate.windowID == CGWindowID(window.windowNumber)
                && candidate.isOnScreen
                && candidate.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier
        })
        let geometry = try #require(CaptureService.geometry(
            for: CGRect(origin: .zero, size: frame.size), screenSize: frame.size, scaleFactor: 2
        ))
        let image = try await CaptureService.captureImage(
            filter: SCContentFilter(desktopIndependentWindow: source), geometry: geometry
        )
        #expect(image.width == geometry.pixelWidth)
        #expect(image.height == geometry.pixelHeight)
        let result = try await OCRService().recognizeText(from: image, languages: ["en"])
        #expect(result.trimmingCharacters(in: .whitespacesAndNewlines) == "Hello World")
    }
}

extension CaptureServiceTests {
    // MARK: - Scale Factor

    @Test func geometryAtScale1() {
        let geometry = CaptureService.geometry(
            for: CGRect(x: 100, y: 200, width: 300, height: 400),
            screenSize: screen,
            scaleFactor: 1.0
        )
        #expect(geometry == Geometry(
            sourceRect: CGRect(x: 100, y: 480, width: 300, height: 400),
            pixelWidth: 300,
            pixelHeight: 400
        ))
    }

    @Test func geometryAtScale1Point5() {
        let geometry = CaptureService.geometry(
            for: CGRect(x: 100, y: 200, width: 300, height: 400),
            screenSize: screen,
            scaleFactor: 1.5
        )
        #expect(geometry == Geometry(
            sourceRect: CGRect(x: 100, y: 480, width: 300, height: 400),
            pixelWidth: 450,
            pixelHeight: 600
        ))
    }

    @Test func geometryAtScale2() {
        let geometry = CaptureService.geometry(
            for: CGRect(x: 50, y: 100, width: 200, height: 150),
            screenSize: CGSize(width: 1440, height: 900),
            scaleFactor: 2.0
        )
        #expect(geometry == Geometry(
            sourceRect: CGRect(x: 50, y: 650, width: 200, height: 150),
            pixelWidth: 400,
            pixelHeight: 300
        ))
    }

    // MARK: - Vertical Flip

    @Test func rectAtBottomOfScreenMapsToBottomOfCaptureSpace() {
        let geometry = CaptureService.geometry(
            for: CGRect(x: 0, y: 0, width: 100, height: 50),
            screenSize: screen,
            scaleFactor: 1.0
        )
        #expect(geometry?.sourceRect == CGRect(x: 0, y: 1030, width: 100, height: 50))
    }

    @Test func rectAtTopOfScreenMapsToTopOfCaptureSpace() {
        let geometry = CaptureService.geometry(
            for: CGRect(x: 0, y: 1030, width: 100, height: 50),
            screenSize: screen,
            scaleFactor: 1.0
        )
        #expect(geometry?.sourceRect == CGRect(x: 0, y: 0, width: 100, height: 50))
    }

    @Test func fullScreenRectCoversWholeDisplay() {
        let geometry = CaptureService.geometry(
            for: CGRect(origin: .zero, size: screen),
            screenSize: screen,
            scaleFactor: 2.0
        )
        #expect(geometry == Geometry(
            sourceRect: CGRect(origin: .zero, size: screen),
            pixelWidth: 3840,
            pixelHeight: 2160
        ))
    }

    // MARK: - Pixel Boundaries

    @Test func fractionalRectExpandsToPixelBoundaries() {
        let geometry = CaptureService.geometry(
            for: CGRect(x: 10.25, y: 20.25, width: 10.5, height: 10.5),
            screenSize: CGSize(width: 100, height: 100),
            scaleFactor: 2.0
        )
        #expect(geometry == Geometry(
            sourceRect: CGRect(x: 10, y: 69, width: 11, height: 11),
            pixelWidth: 22,
            pixelHeight: 22
        ))
    }

    // MARK: - Clipping

    @Test func rectOverlappingBottomLeftIsClipped() {
        let geometry = CaptureService.geometry(
            for: CGRect(x: -50, y: -50, width: 100, height: 100),
            screenSize: CGSize(width: 200, height: 100),
            scaleFactor: 1.0
        )
        #expect(geometry == Geometry(
            sourceRect: CGRect(x: 0, y: 50, width: 50, height: 50),
            pixelWidth: 50,
            pixelHeight: 50
        ))
    }

    @Test func rectOverlappingTopRightIsClipped() {
        let geometry = CaptureService.geometry(
            for: CGRect(x: 150, y: 80, width: 100, height: 100),
            screenSize: CGSize(width: 200, height: 100),
            scaleFactor: 2.0
        )
        #expect(geometry == Geometry(
            sourceRect: CGRect(x: 150, y: 0, width: 50, height: 20),
            pixelWidth: 100,
            pixelHeight: 40
        ))
    }

    // MARK: - No Geometry

    @Test(arguments: [
        CGRect(x: 5000, y: 5000, width: 100, height: 100),
        CGRect(x: -200, y: 0, width: 100, height: 100),
        // 画面の端に接しているだけで重なりがない範囲
        CGRect(x: 1920, y: 0, width: 100, height: 100),
        CGRect(x: 0, y: 0, width: 0, height: 100),
        CGRect(x: 0, y: 0, width: 100, height: 0)
    ])
    func rectWithoutVisibleAreaHasNoGeometry(rect: CGRect) {
        #expect(CaptureService.geometry(for: rect, screenSize: screen, scaleFactor: 2.0) == nil)
    }

    @Test(arguments: [CGFloat(0), -1, .infinity, .nan, .greatestFiniteMagnitude])
    func invalidScaleFactorHasNoGeometry(scaleFactor: CGFloat) {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 100)
        #expect(CaptureService.geometry(for: rect, screenSize: screen, scaleFactor: scaleFactor) == nil)
    }

    @Test func nonFiniteCoordinatesAreRejected() {
        let invalid = CGRect(x: CGFloat.nan, y: 0, width: 1, height: 1)
        #expect(CaptureService.geometry(for: invalid, screenSize: screen, scaleFactor: 1) == nil)
        let infinite = CGSize(width: 100, height: CGFloat.infinity)
        #expect(CaptureService.geometry(for: .infinite, screenSize: infinite, scaleFactor: 1) == nil)
    }

    // MARK: - Invalid Region Errors

    /// ここで渡す範囲はすべて `geometry` が nil を返すので、実際のキャプチャには進まない。
    @Test(arguments: [
        (CGRect(x: 0, y: 0, width: 0, height: 100), CGFloat(2)),
        (CGRect(x: 0, y: 0, width: 100, height: 0), CGFloat(2)),
        (CGRect(x: 0, y: 0, width: 100, height: 100), CGFloat(-1)),
        (CGRect(x: 0, y: 0, width: 100, height: 100), CGFloat(0)),
        (CGRect(x: 5000, y: 5000, width: 100, height: 100), CGFloat(2))
    ])
    func invalidRegionThrows(rect: CGRect, scaleFactor: CGFloat) async {
        await #expect(throws: CaptureError.invalidRegion) {
            try await CaptureService().captureRegion(
                rect,
                displayID: 1,
                screenSize: screen,
                scaleFactor: scaleFactor
            )
        }
    }

    // MARK: - CaptureError Descriptions

    @Test(arguments: [
        (CaptureError.noDisplay, "ディスプレイが見つかりません"),
        (CaptureError.invalidRegion, "無効なキャプチャ領域です")
    ])
    func captureErrorIsTranslatedToJapanese(error: CaptureError, expected: String) throws {
        let bundle = try localizationBundle(for: "ja")
        #expect(error.localizedDescription(bundle: bundle) == expected)
    }

    @Test(arguments: [
        (CaptureError.noDisplay, "No display found"),
        (CaptureError.invalidRegion, "Invalid capture region")
    ])
    func captureErrorIsShownInEnglish(error: CaptureError, expected: String) throws {
        let bundle = try localizationBundle(for: "en")
        #expect(error.localizedDescription(bundle: bundle) == expected)
    }
}
