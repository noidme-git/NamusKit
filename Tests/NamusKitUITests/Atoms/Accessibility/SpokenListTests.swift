import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct SpokenListTests {
    @Test("No parts read as nothing, one as itself, and more in order with the language's comma between each")
    func joins() {
        #expect(SpokenList.joined([]) == nil)
        #expect(SpokenList.joined([Text(verbatim: "Home")])?.spokenWords == "Home")
        let three = SpokenList.joined([Text(verbatim: "Home"), Text(verbatim: "Ada Lovelace"), Text(verbatim: "Pune")])
        #expect(three?.spokenWords == "Home, Ada Lovelace, Pune")
    }
}
