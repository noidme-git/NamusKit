import NamusKitUITesting
import Testing
@testable import NamusKitUI

@MainActor
struct ActionSourceTests {
    @Test("A source reads as a word a log entry can carry as its value, each its own")
    func descriptions() {
        #expect(ActionSource.gesture.description == "gesture")
        #expect(ActionSource.accessibilityAction.description == "accessibilityAction")
        #expect(Set(ActionSource.allCases.map(\.description)).count == ActionSource.allCases.count)
        for source in ActionSource.allCases {
            #expect(Written.hasEntryShape("replied source=\(source)"), "\(source)")
        }
    }
}
