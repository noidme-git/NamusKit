import Testing
@testable import NamusKitUI

struct ActionSourceTests {
    @Test("A source reads as a word or two a log can carry, each its own")
    func descriptions() {
        #expect(ActionSource.gesture.description == "gesture")
        #expect(ActionSource.accessibilityAction.description == "accessibility-action")
        #expect(Set(ActionSource.allCases.map(\.description)).count == ActionSource.allCases.count)
    }
}
