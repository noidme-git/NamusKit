import NamusKitChatUI
import NamusKitMessaging
import NamusKitUI
import Testing

/// A message's reactions, one per person, become one tally per emoji, most given first.
struct ReactionSummaryTests {
    let people = TestPeople()
    let mei = TestPerson("mei")

    @Test("No reaction makes no tally")
    func none() {
        #expect(ReactionSummary.summaries(of: [], you: you.fingerprint).isEmpty)
    }

    @Test("Each emoji is counted once per person who gave it, and marks the person viewing's")
    func counts() {
        let tally = ReactionSummary.summaries(
            of: [reaction("👍", by: asha), reaction("👍", by: you), reaction("❤️", by: ravi)],
            you: you.fingerprint
        )
        #expect(tally == [
            ReactionSummary(.emoji("👍"), count: 2, includesYou: true),
            ReactionSummary(.emoji("❤️"), count: 1, includesYou: false)
        ])
    }

    @Test("The most given come first, then the one given first, then by emoji")
    func order() {
        let tally = ReactionSummary.summaries(
            of: [
                reaction("😂", by: asha, at: 30),
                reaction("🙏", by: ravi, at: 10),
                reaction("😮", by: mei, at: 10),
                reaction("😂", by: you, at: 40),
                reaction("🔥", by: TestPerson("lee"), at: 20)
            ],
            you: you.fingerprint
        )
        #expect(tally.map(\.id) == ["😂", "😮", "🙏", "🔥"])
        #expect(tally.map(\.count) == [2, 1, 1, 1])
    }

    @Test("Emoji made of several scalars stay one reaction each")
    func composedEmoji() {
        let tally = ReactionSummary.summaries(
            of: [reaction("👍🏽", by: asha), reaction("👍", by: ravi), reaction("👩‍👩‍👧‍👦", by: you)],
            you: you.fingerprint
        )
        #expect(Set(tally.map(\.id)) == ["👍🏽", "👍", "👩‍👩‍👧‍👦"])
        #expect(tally.first { $0.id == "👩‍👩‍👧‍👦" }?.includesYou == true)
    }
}
