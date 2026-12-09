import SwiftUI
import Testing
@testable import NamusKitUI

struct AccessibleElementTests {
    @Test("By default an element adds nothing: the view's own label and activation, no value, traits, actions or taps")
    func defaults() {
        let element = AccessibleElement<ActionSource>()
        #expect(!element.isHidden)
        #expect(element.label == nil)
        #expect(element.value == nil)
        #expect(element.traits.isEmpty)
        #expect(element.activation == nil)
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
        func named(_ name: String) -> AccessibleElement<ActionSource> {
            AccessibleElement(actions: [.init(name: Text(verbatim: name), action: .accessibilityAction)])
        }
        #expect(named("Reply") == named("Reply"))
        #expect(named("Reply") != named("Forward"))
        #expect(AccessibleElement<Never>(traits: .isButton) != AccessibleElement(traits: [.isButton, .isSelected]))
        #expect(AccessibleElement<ActionSource>(activation: .accessibilityAction) != AccessibleElement())
    }
}
