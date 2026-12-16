@testable import SnapOCR
import SwiftUI
import Testing

@MainActor
struct HoverBindingTests {
    @Test func lateExitKeepsTheNewItemHighlighted() {
        var highlighted: Int?
        let binding = Binding(get: { highlighted }, set: { highlighted = $0 })
        let first = binding.hoverAction(for: 1)
        let second = binding.hoverAction(for: 2)
        first(true)
        #expect(highlighted == 1)
        second(true)
        first(false)
        #expect(highlighted == 2)
        second(false)
        #expect(highlighted == nil)
    }

    @Test func buttonHighlightFollowsPointer() {
        var highlighted = false
        let binding = Binding(get: { highlighted }, set: { highlighted = $0 })
        binding.setHover(true)
        #expect(highlighted)
        binding.setHover(false)
        #expect(!highlighted)
    }
}
