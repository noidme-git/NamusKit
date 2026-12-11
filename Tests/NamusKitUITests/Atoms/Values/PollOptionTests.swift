import SwiftUI
import Testing
@testable import NamusKitUI

struct PollOptionTests {
    @Test("An option's share is its votes over the app's total", arguments: [
        (3, 4, 0.75),
        (0, 4, 0),
        (4, 4, 1)
    ])
    func share(votes: Int, total: Int, expected: Double) {
        #expect(Self.option(votes: votes).share(of: total) == expected)
    }

    /// A poll whose results showed before anyone voted drew as if they were hidden, with no count and no value.
    @Test("Hidden results give no share; shown results with no total, as before anyone has voted, a share of none")
    func noShare() {
        #expect(Self.option(votes: nil).share(of: 10) == nil)
        #expect(Self.option(votes: nil).share(of: 0) == nil)
        #expect(Self.option(votes: 0).share(of: 0) == 0)
        #expect(Self.option(votes: 3).share(of: 0) == 0)
        #expect(Self.option(votes: 3).share(of: -5) == 0)
    }

    @Test("A share is never more than the whole, and a count below zero is none")
    func bounds() {
        #expect(Self.option(votes: 7).share(of: 5) == 1)
        #expect(Self.option(votes: -3).share(of: 5) == 0)
    }

    @Test("A new option has hidden results and isn't chosen")
    func defaults() {
        let option = PollOption(id: "a", title: Text(verbatim: "Saturday"))
        #expect(option.voteCount == nil)
        #expect(!option.isChosen)
    }

    private static func option(votes: Int?) -> PollOption {
        PollOption(id: "option", title: Text(verbatim: "Option"), voteCount: votes)
    }
}
