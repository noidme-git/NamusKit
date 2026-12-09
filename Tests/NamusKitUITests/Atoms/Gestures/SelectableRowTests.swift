import SwiftUI
import Testing
@testable import NamusKitUI

struct SelectableRowTests {
    @Test("While its list doesn't select, the row is left as it was: its parts read as before, no activation added")
    func notSelecting() {
        for isSelected in [false, true] {
            let accessibility = SelectableRowLook.accessibility(isSelecting: false, isSelected: isSelected)
            #expect(accessibility == ViewAccessibility(element: .container))
            #expect(accessibility.activation == nil, "the row's own elements are activated, not the row")
            #expect(!accessibility.isControl, "the row takes taps as it did")
        }
    }

    @Test("While selecting, VoiceOver reads the row as one button, by its own words, selected while it's ticked")
    func selecting() {
        let unticked = SelectableRowLook.accessibility(isSelecting: true, isSelected: false)
        #expect(unticked.element == .combined)
        #expect(unticked.traits == .isButton)
        #expect(unticked.label == .own, "the row's own words")
        #expect(!unticked.isHidden)
        let ticked = SelectableRowLook.accessibility(isSelecting: true, isSelected: true)
        #expect(ticked.traits == [.isButton, .isSelected])
    }

    /// The row's element changes kind as its list starts and stops selecting; the seam keeps the row's identity
    /// through that, so the row's own state survives.
    @Test("Starting or stopping selecting changes only the kind of element, never whether the row is one")
    func keepsItsStructure() {
        let selecting = SelectableRowLook.accessibility(isSelecting: true, isSelected: false)
        let notSelecting = SelectableRowLook.accessibility(isSelecting: false, isSelected: false)
        #expect(selecting.element.children != nil)
        #expect(notSelecting.element.children != nil)
        #expect(selecting.label == notSelecting.label)
        #expect(selecting.minimumHitSide == notSelecting.minimumHitSide)
    }

    @Test("The target over the row is skipped by VoiceOver, and takes taps over the minimum area while selecting")
    func target() {
        #expect(SelectableRowLook.target.isHidden)
        #expect((SelectableRowLook.target.minimumHitSide ?? 0) >= HitArea.minimumSize)
    }

    @Test("While selecting, activating the row ticks or unticks it, as a tap does, and it offers no other action")
    func activation() {
        for isSelected in [false, true] {
            let accessibility = SelectableRowLook.accessibility(isSelecting: true, isSelected: isSelected)
            #expect(accessibility.activation?.value(as: ActionSource.self) == .accessibilityAction)
            #expect(accessibility.actions.isEmpty)
        }
    }

    @Test("Ticked shows by the mark's shape as well as its colour")
    func tickShowsByShape() {
        let ticked = SelectionMarkLook.symbol(.multiple, isSelected: true)
        #expect(ticked != SelectionMarkLook.symbol(.multiple, isSelected: false))
    }
}
