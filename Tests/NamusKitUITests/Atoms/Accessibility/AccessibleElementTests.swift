import SwiftUI
import Testing
@testable import NamusKitUI

struct AccessibleElementTests {
    @Test("By default an element adds nothing: the view's own label, no value, traits or actions, and no taps taken")
    func defaults() {
        let element = AccessibleElement<Never>()
        #expect(!element.isHidden)
        #expect(element.label == nil)
        #expect(element.value == nil)
        #expect(element.traits.isEmpty)
        #expect(element.actions.isEmpty)
        #expect(element.inputLabels.isEmpty)
        #expect(element.hitSide == 0)
    }

    @Test("A hidden element is skipped by VoiceOver and takes no taps")
    func hidden() {
        let element = AccessibleElement<Never>.hidden
        #expect(element.isHidden)
        #expect(element.hitSide == 0)
        #expect(element != AccessibleElement())
    }

    @Test("Elements compare by what a person hears and can do")
    func equality() {
        let reply = AccessibleElement<SingleAction>(actions: [.init(name: Text(verbatim: "Reply"), action: .perform)])
        #expect(reply == AccessibleElement(actions: [.init(name: Text(verbatim: "Reply"), action: .perform)]))
        #expect(reply != AccessibleElement(actions: [.init(name: Text(verbatim: "Forward"), action: .perform)]))
        #expect(AccessibleElement<Never>(traits: .isButton) != AccessibleElement(traits: [.isButton, .isSelected]))
    }
}
