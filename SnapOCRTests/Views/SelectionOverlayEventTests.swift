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
        let escape = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false,
            keyCode: UInt16(kVK_Escape)
        ))

        overlay.keyDown(with: escape)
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

    private func mouseEvent(_ type: NSEvent.EventType, at point: CGPoint) throws -> NSEvent {
        // イベントはビューに直接渡し、OS のイベントキューには登録しない。
        try #require(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 0
        ))
    }
}
