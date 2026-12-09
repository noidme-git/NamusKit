import SwiftUI
import Testing
@testable import NamusKitUI

struct ReactionSummaryTests {
    @Test("A reaction is identified by its emoji or its symbol's name")
    func identifier() {
        #expect(ReactionSummary(.emoji("👍"), count: 2).id == "👍")
        #expect(ReactionSummary(.symbol(systemImage: "heart.fill", title: Text("Like")), count: 2).id == "heart.fill")
    }

    @Test("The person's own reaction counts at least one, before the app's tally catches up", arguments: [
        (0, true, 1),
        (3, true, 3),
        (0, false, 0),
        (4, false, 4),
        (-2, false, 0),
        (-2, true, 1)
    ])
    func shownCount(count: Int, includesYou: Bool, shown: Int) {
        #expect(ReactionSummary(.emoji("🎉"), count: count, includesYou: includesYou).shownCount == shown)
    }

    @Test("A symbol whose words change has changed")
    func symbolWords() {
        let like = ReactionSummary(.symbol(systemImage: "heart.fill", title: Text("Like")), count: 1)
        let love = ReactionSummary(.symbol(systemImage: "heart.fill", title: Text("Love")), count: 1)
        #expect(like != love)
        #expect(like.id == love.id)
    }
}
