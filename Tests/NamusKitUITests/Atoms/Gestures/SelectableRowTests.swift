import SwiftUI
import Testing
@testable import NamusKitUI

struct SelectableRowTests {
    @Test("While its list doesn't select, the row is left as it was: nothing added, no activation, no taps taken")
    func notSelecting() {
        for isSelected in [false, true] {
            let element = SelectableRowLook.element(isSelecting: false, isSelected: isSelected)
            #expect(element == AccessibleElement())
            #expect(element.activation == nil, "the row's own elements are activated, not the row")
            #expect(element.hitSide == 0)
        }
    }

    @Test("While selecting, VoiceOver reads the row as one button, selected while it's ticked, over the minimum area")
    func selecting() {
        let unticked = SelectableRowLook.element(isSelecting: true, isSelected: false)
        #expect(unticked.traits == .isButton)
        #expect(unticked.label == nil, "the row's own words")
        #expect(!unticked.isHidden)
        #expect(unticked.hitSide >= HitArea.minimumSize)
        let ticked = SelectableRowLook.element(isSelecting: true, isSelected: true)
        #expect(ticked.traits == [.isButton, .isSelected])
    }

    @Test("While selecting, activating the row ticks or unticks it, as a tap does, and it offers no other action")
    func activation() {
        for isSelected in [false, true] {
            let element = SelectableRowLook.element(isSelecting: true, isSelected: isSelected)
            #expect(element.activation == .accessibilityAction)
            #expect(element.actions.isEmpty)
        }
    }

    @Test("Ticked shows by the mark's shape as well as its colour")
    func tickShowsByShape() {
        let ticked = SelectionMarkLook.symbol(.multiple, isSelected: true)
        #expect(ticked != SelectionMarkLook.symbol(.multiple, isSelected: false))
    }
}
