import NamusKitNostr
import Testing

/// What each answer a relay gives means, read through ``RelayReason/meaning(held:)``, the one table of it: done,
/// retry soon or later, a login or work needed, too old, held, or refused for good.
///
/// The messages are made up, in the forms NIP-01 and NIP-42 give, or in the words relays commonly use for an older
/// version and a deleted event, with a bracketed rule at the end where a relay names one.
struct RelayReasonMeaningTests {
    /// The held pattern a plan gives when its relay holds events for review: `restricted: held …`.
    static let held = RelayReason.Pattern(code: .restricted, wordsStartingWith: "held")

    /// One message for each code, and what it means.
    static let table: [(message: String, meaning: RelayReason.Meaning)] = [
        ("duplicate: already have this event", .done),
        ("rate-limited: slow down", .retrySoon),
        ("auth-required: log in to publish", .needsLogin),
        ("pow: difficulty 20 is needed", .needsWork),
        ("restricted: members only", .refused),
        ("blocked: this key is banned", .refused),
        ("invalid: the signature doesn't verify", .refused),
        ("unsupported: kind 4 isn't taken here", .refused),
        ("mute: no one is listening", .refused),
        ("replaced: have newer event", .refused),
        ("deleted: user requested deletion", .refused),
        ("error: the database is down", .retryLater)
    ]

    @Test("Each code means what the table says", arguments: table)
    func eachCodeMeansWhatTheTableSays(row: (message: String, meaning: RelayReason.Meaning)) {
        #expect(RelayReason(row.message).meaning(held: Self.held) == row.meaning)
        #expect(RelayReason(row.message).meaning(held: nil) == row.meaning)
    }

    @Test func theTableHasARowForEveryCode() {
        #expect(Set(Self.table.compactMap { RelayReason($0.message).code }) == Set(RelayReason.Code.allCases))
    }

    @Test(
        "A message with no code this kit knows means the relay failed: retry later",
        arguments: ["", "something went wrong", "busy: try again", "held for review"]
    )
    func aMessageWithNoKnownCodeMeansRetryLater(message: String) {
        #expect(RelayReason(message).meaning(held: Self.held) == .retryLater)
    }

    // MARK: Held

    @Test(arguments: ["restricted: held for review", "restricted: held for review [hold.new-key]", "RESTRICTED:held"])
    func theHeldPatternMeansHeld(message: String) {
        #expect(RelayReason(message).meaning(held: Self.held) == .held)
    }

    @Test func withoutAHeldPatternAHeldAnswerIsARefusal() {
        #expect(RelayReason("restricted: held for review").meaning(held: nil) == .refused)
    }

    @Test(
        "Only the pattern's code, with words that start as it says, is held",
        arguments: ["blocked: held for review", "restricted: not held", "restricted: Held for review"]
    )
    func onlyTheWholePatternIsHeld(message: String) {
        #expect(RelayReason(message).meaning(held: Self.held) == .refused)
    }

    @Test func aHeldPatternNeverTurnsADuplicateIntoHeld() {
        let held = RelayReason.Pattern(code: .duplicate, wordsStartingWith: "")
        #expect(RelayReason("duplicate: held already").meaning(held: held) == .done)
    }

    // MARK: Rules that change the meaning

    @Test(arguments: ["invalid: created_at is too old [dates.past]", "restricted: too old [dates.past@created_at]"])
    func anEventTooOldForTheRelaysDatesIsToBeMadeAgain(message: String) {
        #expect(RelayReason(message).meaning(held: Self.held) == .tooOld)
    }

    @Test func anotherDateRuleIsARefusal() {
        #expect(RelayReason("invalid: created_at is too far ahead [dates.future]").meaning(held: nil) == .refused)
    }

    @Test(
        "A reached quota is refused for good, whatever its code: sending again soon won't free it",
        arguments: [
            "rate-limited: ten new listings a day [quota.new-per-day]",
            "blocked: five active listings at most [quota.active-per-category retry=3600]",
            "rate-limited: too many [quota]"
        ]
    )
    func aReachedQuotaIsARefusal(message: String) {
        #expect(RelayReason(message).meaning(held: Self.held) == .refused)
    }

    @Test func aRateLimitWithAnotherRuleStillMeansRetrySoon() {
        #expect(RelayReason("rate-limited: slow down [rate.network retry=3]").meaning(held: nil) == .retrySoon)
    }
}
