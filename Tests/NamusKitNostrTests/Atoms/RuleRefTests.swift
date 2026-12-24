import NamusKitNostr
import Testing

/// The rule a relay names at the end of its message, `[ruleid@field retry=N]`, read by ``RelayReason/ruleRef`` and
/// ``RelayReason/retryAfter``: each form the reason grammar gives, and words that only look like one.
struct RuleRefTests {
    // MARK: Each form

    @Test func aRuleAlone() {
        let reason = RelayReason("restricted: held for review [hold.new-key]")
        #expect(reason.ruleRef == RelayReason.RuleRef(rule: "hold.new-key", field: nil))
        #expect(reason.retryAfter == nil)
    }

    @Test func aRuleWithTheFieldItFoundAProblemIn() {
        let reason = RelayReason("invalid: phone numbers aren't allowed [content.phone@content]")
        #expect(reason.ruleRef?.rule == "content.phone")
        #expect(reason.ruleRef?.field == "content")
        #expect(reason.retryAfter == nil)
    }

    @Test func aTagNameAsTheField() {
        #expect(RelayReason("invalid: the price is missing [listing.price@price_2]").ruleRef?.field == "price_2")
    }

    @Test func aRuleWithARetryElement() {
        let reason = RelayReason("rate-limited: slow down [rate.network retry=3]")
        #expect(reason.ruleRef == RelayReason.RuleRef(rule: "rate.network", field: nil))
        #expect(reason.retryAfter == .seconds(3))
    }

    @Test func aRuleWithAFieldAndARetryElement() {
        let reason = RelayReason("rate-limited: this key writes too fast [rate.key@pubkey retry=12]")
        #expect(reason.ruleRef == RelayReason.RuleRef(rule: "rate.key", field: "pubkey"))
        #expect(reason.retryAfter == .seconds(12))
    }

    /// A relay writes no `retry=0`: a wait of none is no retry element at all. So the brackets are words, and the
    /// answer never asks a client to send again at once, over and over.
    @Test func aRetryOfZeroSecondsNamesNoRule() {
        let reason = RelayReason("rate-limited: slow down [rate.network retry=0]")
        #expect(reason.ruleRef == nil)
        #expect(reason.retryAfter == nil)
    }

    /// 2^31 − 1 seconds, the longest wait a relay writes: the largest number every client's integer holds.
    @Test func theLongestRetryARelayWritesIsRead() {
        let reason = RelayReason("rate-limited: slow down [rate.network retry=2147483647]")
        #expect(reason.ruleRef == RelayReason.RuleRef(rule: "rate.network", field: nil))
        #expect(reason.retryAfter == .seconds(2_147_483_647))
    }

    @Test func aMessageWithoutABracketedRuleNamesNone() {
        let reason = RelayReason("rate-limited: slow down")
        #expect(reason.ruleRef == nil)
        #expect(reason.retryAfter == nil)
    }

    // MARK: What a rule says

    @Test(arguments: ["blocked: limit reached [quota.active-per-category]", "rate-limited: no more [quota]"])
    func aQuotaRuleMeansALimitReached(message: String) {
        #expect(RelayReason(message).ruleRef?.isLimitReached == true)
    }

    @Test(arguments: ["rate-limited: slow down [rate.network]", "invalid: no [quotas.x]", "invalid: no [quota-x]"])
    func anotherRuleIsNoLimitReached(message: String) {
        #expect(RelayReason(message).ruleRef?.isLimitReached == false)
    }

    // MARK: Words that only look like a rule

    @Test(
        "Words that don't keep to the grammar name no rule and no retry",
        arguments: [
            "invalid: see [Docs]",
            "invalid: the tags [a, b]",
            "invalid: [content.phone] is in the words",
            "invalid: word[content.phone]",
            "invalid: empty field [content.phone@]",
            "invalid: no rule [@content]",
            "invalid: a field in capitals [content.phone@Content]",
            "invalid: a dotted field [content.phone@content.body]",
            "invalid: two fields [content.phone@content@tags]",
            "invalid: nothing inside []",
            "invalid: closed twice [content.phone]]",
            "invalid: a space after it [content.phone] ",
            "rate-limited: no seconds [rate.network retry=]",
            "rate-limited: seconds with a unit [rate.network retry=3s]",
            "rate-limited: negative seconds [rate.network retry=-3]",
            "rate-limited: a sign [rate.network retry=+3]",
            "rate-limited: a fraction [rate.network retry=1.5]",
            "rate-limited: a leading zero [rate.network retry=03]",
            "rate-limited: more seconds than a relay writes [rate.network retry=2147483648]",
            "rate-limited: more seconds than an Int holds [rate.network retry=99999999999999999999]",
            "rate-limited: two retries [rate.network retry=3 retry=4]",
            "rate-limited: two spaces [rate.network  retry=3]",
            "rate-limited: a retry with no rule [retry=3]",
            "rate-limited: another element [rate.network wait=3]",
            "rate-limited: the retry first [retry=3 rate.network]",
            "no code at all [content.phone]",
            "unknown: a code this kit doesn't know [content.phone]"
        ]
    )
    func wordsThatOnlyLookLikeARule(message: String) {
        let reason = RelayReason(message)
        #expect(reason.ruleRef == nil)
        #expect(reason.retryAfter == nil)
    }

    @Test func aRuleNamedInTheWordsBeforeTheEndIsntTheReasonsRule() {
        let reason = RelayReason("invalid: see [content.phone] and [content.email@content]")
        #expect(reason.ruleRef == RelayReason.RuleRef(rule: "content.email", field: "content"))
    }
}
