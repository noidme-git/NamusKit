import SwiftUI
import Testing
@testable import NamusKitUI

struct FactTests {
    @Test("A concealed fact holds no value, only its label")
    func concealedHoldsNoValue() {
        let fact = Fact(id: "income", label: Text("Income"), value: .concealed)
        #expect(fact.value == .concealed)
        #expect(Mirror(reflecting: fact.value).children.isEmpty)
    }

    @Test("A shown fact keeps the value the app formatted")
    func shownKeepsValue() {
        let fact = Fact(id: "height", label: Text("Height"), value: .shown(Text(verbatim: "172 cm")))
        #expect(fact.value == .shown(Text(verbatim: "172 cm")))
        #expect(fact.value != .concealed)
    }
}
