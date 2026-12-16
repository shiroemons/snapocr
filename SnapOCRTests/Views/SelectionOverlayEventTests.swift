import AppKit
import Carbon.HIToolbox
@testable import SnapOCR
import Testing

@Suite("SelectionOverlay Event Tests")
@MainActor
final class SelectionOverlayEventTests {
    private let overlay = SelectionOverlayView(frame: CGRect(x: 0, y: 0, width: 120, height: 80))
    private let start = CGPoint(x: 20, y: 30)
    private var selections: [CGRect] = []
    private var cancellations = 0

    init() {
        overlay.onSelectionCompleted = { [weak self] in self?.selections.append($0) }
        overlay.onSelectionCancelled = { [weak self] in self?.cancellations += 1 }
    }

    @Test func cancelledTaskDoesNotPresentRegionSelector() async {
        let task = Task { @MainActor in await DefaultRegionSelector().selectRegion() }
        task.cancel()
        let result = await task.value
        #expect(result == nil)
    }
}

extension WindowLifecycleTests {
    @Test func visibleOverlayTracksMovementAndEscapeDismissesIt() async throws {
        let screen = try #require(NSScreen.main)
        let window = SelectionOverlayWindow(screen: screen)
        defer { window.dismiss() }
        let view = window.overlayView
        window.show()
        #expect(window.isVisible)
        #expect(window.firstResponder === view)
        view.updateTrackingAreas()
        view.updateTrackingAreas()
        #expect(view.trackingAreas.count == 1)
        let start = CGPoint(x: 20, y: 30)
        view.mouseMoved(with: try mouseEvent(.mouseMoved, at: start))
        #expect(view.mouseLocation == start)
        // 静止中にもタイマーがマウス位置を更新し、再表示時の古い座標が残らないことを確認する。
        let outside = CGPoint(x: -100, y: -100)
        view.mouseLocation = outside
        await waitUntil("マウス位置を再取得") { view.mouseLocation != outside }
        window.overlayView.onSelectionCancelled = { [weak window] in window?.dismiss() }
        view.keyDown(with: try escapeKey())
        #expect(!window.isVisible)
        #expect(window.ignoresMouseEvents)
        #expect(view.onSelectionCancelled == nil)
    }
}

extension SelectionOverlayEventTests {
    @Test func completionReturnsDisplayGeometryAndDisarmsCancellation() async throws {
        let rect = CGRect(x: 2, y: 3, width: 50, height: 30)
        let result = await SelectionOverlayWindow.selectRegion { window in
            #expect(window.canBecomeKey && window.canBecomeMain)
            #expect(window.acceptsMouseMovedEvents)
            #expect(window.overlayView.acceptsFirstMouse(for: nil))
            #expect(window.makeFirstResponder(window.overlayView))
            window.overlayView.onSelectionCompleted?(rect)
            #expect(window.ignoresMouseEvents)
            #expect(window.overlayView.onSelectionCancelled == nil)
            #expect(window.overlayView.onSelectionCompleted == nil)
        }
        let selection = try #require(result)
        let display = try #require(NSScreen.screens.first { screen in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
            return number as? CGDirectDisplayID == selection.displayID
        })
        #expect(selection.rect == rect)
        #expect(selection.screenSize == display.frame.size)
        #expect(selection.scaleFactor == display.backingScaleFactor)
    }

    @Test func cancellationWhileWaitingDisarmsCompletion() async throws {
        var presented: SelectionOverlayWindow?
        let task = Task { @MainActor in
            await SelectionOverlayWindow.selectRegion { presented = $0 }
        }
        defer { task.cancel() }
        await waitUntil("選択の開始") { presented != nil }
        let window = try #require(presented)
        task.cancel()
        let result = await task.value
        #expect(result == nil)
        #expect(window.ignoresMouseEvents)
        #expect(window.overlayView.onSelectionCompleted == nil)
        #expect(window.overlayView.onSelectionCancelled == nil)
    }

    @Test func draggingDimsOnlyOutsideSelection() throws {
        let background = try #require(overlay.bitmapImageRepForCachingDisplay(in: overlay.bounds))
        overlay.cacheDisplay(in: overlay.bounds, to: background)
        let before = try #require(background.colorAt(x: 5, y: 5))
        overlay.mouseDown(with: try mouseEvent(.leftMouseDown, at: start))
        overlay.mouseDragged(with: try mouseEvent(.leftMouseDragged, at: CGPoint(x: 90, y: 60)))
        let bitmap = try #require(overlay.bitmapImageRepForCachingDisplay(in: overlay.bounds))
        overlay.cacheDisplay(in: overlay.bounds, to: bitmap)
        let outside = try #require(bitmap.colorAt(x: 5, y: 5))
        // ビューの座標はポイント、ビットマップはピクセル。どの倍率でも選択枠の内側を測る。
        let inside = try #require(bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2))
        #expect(outside.alphaComponent > before.alphaComponent)
        #expect(inside.alphaComponent < outside.alphaComponent)
    }

    @Test func cursorReusesUnchangedLabelAndKeepsCrosshairAligned() throws {
        overlay.mouseLocation = start
        let original = overlay.makeCursorWithLabel()
        overlay.mouseLocation.x += 0.5
        #expect(overlay.makeCursorWithLabel() === original)
        overlay.mouseLocation.x += 1
        let moved = overlay.makeCursorWithLabel()
        #expect(moved !== original)
        #expect(moved.hotSpot == original.hotSpot)

        overlay.mouseDown(with: try mouseEvent(.leftMouseDown, at: start))
        overlay.mouseDragged(with: try mouseEvent(.leftMouseDragged, at: CGPoint(x: 110, y: 70)))
        let drag = overlay.makeCursorWithLabel()
        #expect(drag !== moved)
        #expect(drag.hotSpot == original.hotSpot)
        #expect(drag.image.tiffRepresentation != nil)
    }

    @Test func mouseUpCompletesDragWithinOverlayBounds() throws {
        overlay.mouseDown(with: try mouseEvent(.leftMouseDown, at: start))
        overlay.mouseDragged(with: try mouseEvent(.leftMouseDragged, at: CGPoint(x: 100, y: 60)))

        #expect(selections.isEmpty)
        #expect(cancellations == 0)

        overlay.mouseUp(with: try mouseEvent(.leftMouseUp, at: CGPoint(x: 150, y: 100)))

        #expect(selections == [CGRect(x: 20, y: 30, width: 100, height: 50)])
        #expect(cancellations == 0)
    }

    @Test(arguments: [CGPoint(x: 20, y: 30), CGPoint(x: 22, y: 60), CGPoint(x: 80, y: 32)])
    func clickOrTooNarrowSelectionCancels(end: CGPoint) throws {
        overlay.mouseDown(with: try mouseEvent(.leftMouseDown, at: start))
        overlay.mouseUp(with: try mouseEvent(.leftMouseUp, at: end))

        #expect(selections.isEmpty)
        #expect(cancellations == 1)
    }

    @Test func escapeCancelsDragAndIgnoresItsMouseUp() throws {
        let end = CGPoint(x: 100, y: 60)
        overlay.mouseDown(with: try mouseEvent(.leftMouseDown, at: start))
        overlay.mouseDragged(with: try mouseEvent(.leftMouseDragged, at: end))
        overlay.keyDown(with: try escapeKey())
        overlay.mouseUp(with: try mouseEvent(.leftMouseUp, at: end))

        #expect(selections.isEmpty)
        #expect(cancellations == 1)
    }

    @Test func ignoresDragAndReleaseWithoutMouseDown() throws {
        overlay.mouseDragged(with: try mouseEvent(.leftMouseDragged, at: start))
        overlay.mouseUp(with: try mouseEvent(.leftMouseUp, at: start))

        #expect(selections.isEmpty)
        #expect(cancellations == 0)
    }
}

private func escapeKey() throws -> NSEvent {
    try #require(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
        context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false,
        keyCode: UInt16(kVK_Escape)
    ))
}

private func mouseEvent(_ type: NSEvent.EventType, at point: CGPoint) throws -> NSEvent {
    // イベントはビューに直接渡し、OS のイベントキューには登録しない。
    try #require(NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0,
        context: nil, eventNumber: 0, clickCount: 1, pressure: 0
    ))
}
