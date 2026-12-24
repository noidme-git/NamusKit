import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import Testing

/// The relay vectors' `reasons` area: how the kit reads a relay's answer, `prefix: words [ruleid@field retry=N]`, and
/// what it means for the event, so a relay words its answers to mean what it intends.
///
/// Each case's `input` holds a `message`, and the plan's `held` pattern when it has one. Its `expect` holds the parts
/// the kit reads: the `code`, the `words`, the `rule` with its `field`, the `retryAfter` in whole seconds and whether
/// the rule is a quota (`limitReached`), each left out when the message has none; and its `meaning`. Every message is
/// its parts put back together, `code: words`, then ` [rule@field retry=N]` when it names a rule, so a relay that
/// renders those parts writes the same message.
struct ReasonVectorTests {
    /// A relay's message, and the held pattern the plan reads it with, if any.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let message: String
        let held: RelayReason.Pattern?

        init(_ name: String, _ message: String, held: RelayReason.Pattern? = nil) {
            self.name = name
            self.message = message
            self.held = held
        }

        var testDescription: String { name }
    }

    /// The held pattern of a plan whose relay holds events for review: `restricted: held …`.
    static let held = RelayReason.Pattern(code: .restricted, wordsStartingWith: "held")

    /// A message for each code, in the forms NIP-01 and NIP-42 give, and in the words relays commonly use for a version
    /// older than the one they keep and for an event its author deleted.
    static let prefixes = [
        Sample("prefix-duplicate", "duplicate: already have this event"),
        Sample("prefix-pow", "pow: difficulty 26 is less than 30"),
        Sample("prefix-blocked", "blocked: this key is banned"),
        Sample("prefix-rate-limited", "rate-limited: slow down"),
        Sample("prefix-invalid", "invalid: the signature doesn't verify"),
        Sample("prefix-restricted", "restricted: members only"),
        Sample("prefix-mute", "mute: no one is listening"),
        Sample("prefix-error", "error: the database is down"),
        Sample("prefix-auth-required", "auth-required: log in to publish"),
        Sample("prefix-unsupported", "unsupported: kind 4 isn't taken here"),
        Sample("prefix-replaced", "replaced: have newer event"),
        Sample("prefix-deleted", "deleted: user requested deletion"),
        Sample("no-message", ""),
        Sample("no-code", "something went wrong"),
        Sample("a-code-the-kit-doesnt-know", "busy: try again")
    ]

    /// Messages that name a rule, and rules that change what the message means.
    static let rules = [
        Sample("rule", "restricted: members only [access.members]"),
        Sample("rule-with-a-field", "invalid: phone numbers aren't allowed [content.phone@content]"),
        Sample("rule-with-a-tag-for-its-field", "invalid: the price is missing [post.price@price_2]"),
        Sample("rule-quota", "rate-limited: ten new posts a day [quota.new-per-day]"),
        Sample("rule-quota-alone", "blocked: too many [quota]"),
        Sample("rule-that-only-starts-like-a-quota", "invalid: not a quota [quotas.daily]"),
        Sample("rule-dates-past", "invalid: created_at is too old [dates.past]"),
        Sample("rule-dates-past-with-a-field", "restricted: too old [dates.past@created_at]"),
        Sample("rule-dates-future", "invalid: created_at is too far ahead [dates.future]"),
        Sample("rule-the-last-of-two", "invalid: see [content.phone] and [content.email@content]"),
        Sample("rule-without-a-code", "no code at all [content.phone]"),
        Sample("rule-after-a-code-the-kit-doesnt-know", "unknown: a code this kit doesn't know [content.phone]")
    ]

    /// The retry element after a rule, and elements that don't keep to its form.
    static let retries = [
        Sample("retry", "rate-limited: slow down [rate.network retry=3]"),
        Sample("retry-with-a-field", "rate-limited: this key writes too fast [rate.key@pubkey retry=12]"),
        Sample("retry-the-longest", "rate-limited: come back much later [rate.network retry=2147483647]"),
        Sample("retry-on-an-error", "error: busy [load retry=5]"),
        Sample("retry-on-a-quota", "blocked: five active posts at most [quota.active-per-category retry=3600]"),
        Sample("retry-without-seconds", "rate-limited: no seconds [rate.network retry=]"),
        Sample("retry-with-a-unit", "rate-limited: seconds with a unit [rate.network retry=3s]"),
        Sample("retry-negative", "rate-limited: negative seconds [rate.network retry=-3]"),
        Sample("retry-with-a-sign", "rate-limited: a sign [rate.network retry=+3]"),
        Sample("retry-a-fraction", "rate-limited: a fraction [rate.network retry=1.5]"),
        Sample("retry-too-large", "rate-limited: too many seconds [rate.network retry=99999999999999999999]"),
        Sample("retry-twice", "rate-limited: two retries [rate.network retry=3 retry=4]"),
        Sample("retry-after-two-spaces", "rate-limited: two spaces [rate.network  retry=3]"),
        Sample("retry-without-a-rule", "rate-limited: a retry with no rule [retry=3]"),
        Sample("retry-before-the-rule", "rate-limited: the retry first [retry=3 rate.network]"),
        Sample("another-element", "rate-limited: another element [rate.network wait=3]")
    ]

    /// Words in brackets that aren't a rule, retries in a form no relay writes among them: seconds are 1 to 2^31 − 1,
    /// with no leading zero.
    static let lookAlikes = [
        Sample("retry-of-zero-seconds", "rate-limited: slow down [rate.network retry=0]"),
        Sample("retry-with-a-leading-zero", "rate-limited: a leading zero [rate.network retry=03]"),
        Sample("retry-above-the-longest", "rate-limited: more than a relay writes [rate.network retry=2147483648]"),
        Sample("words-in-capitals", "invalid: see [Docs]"),
        Sample("words-with-a-comma", "invalid: the tags [a, b]"),
        Sample("words-before-the-end", "invalid: [content.phone] is in the words"),
        Sample("words-without-a-space-before", "invalid: word[content.phone]"),
        Sample("words-an-empty-field", "invalid: empty field [content.phone@]"),
        Sample("words-an-empty-rule", "invalid: no rule [@content]"),
        Sample("words-a-field-in-capitals", "invalid: a field in capitals [content.phone@Content]"),
        Sample("words-a-dotted-field", "invalid: a dotted field [content.phone@content.body]"),
        Sample("words-two-fields", "invalid: two fields [content.phone@content@tags]"),
        Sample("words-empty-brackets", "invalid: nothing inside []"),
        Sample("words-closed-twice", "invalid: closed twice [content.phone]]"),
        Sample("words-a-space-after", "invalid: a space after it [content.phone] ")
    ]

    /// Held answers, and answers a held pattern doesn't make held.
    static let holds = [
        Sample("held", "restricted: held for review", held: held),
        Sample("held-with-its-rule", "restricted: held for review [hold.new-author]", held: held),
        Sample("held-before-a-date-rule", "restricted: held for review [dates.past]", held: held),
        Sample("held-without-a-pattern", "restricted: held for review"),
        Sample("held-pattern-another-code", "blocked: held for review", held: held),
        Sample("held-pattern-other-words", "restricted: not held", held: held),
        Sample("held-pattern-letter-case", "restricted: Held for review", held: held),
        Sample(
            "held-pattern-never-a-duplicate",
            "duplicate: held already",
            held: RelayReason.Pattern(code: .duplicate, wordsStartingWith: "")
        )
    ]

    static let samples = prefixes + rules + retries + lookAlikes + holds

    /// The kit's reading of `sample`'s message.
    private static func reading(_ sample: Sample) -> ReasonReading {
        let reason = RelayReason(sample.message)
        let rule = reason.ruleRef
        return ReasonReading(
            code: reason.code?.rawValue,
            field: rule?.field,
            limitReached: rule?.isLimitReached,
            meaning: name(of: reason.meaning(held: sample.held)),
            retryAfter: reason.retryAfter?.components.seconds,
            rule: rule?.rule,
            words: String(reason.words)
        )
    }

    /// The meaning's name in the area, as the kit's case is named.
    private static func name(of meaning: RelayReason.Meaning) -> String {
        switch meaning {
        case .done: "done"
        case .retrySoon: "retrySoon"
        case .retryLater: "retryLater"
        case .needsLogin: "needsLogin"
        case .needsWork: "needsWork"
        case .tooOld: "tooOld"
        case .held: "held"
        case .refused: "refused"
        }
    }

    @Test(arguments: samples)
    func eachMessageIsItsPartsPutBackTogether(_ sample: Sample) {
        let reading = Self.reading(sample)
        var message = reading.code.map { "\($0): \(reading.words)" } ?? reading.words
        if let rule = reading.rule {
            let field = reading.field.map { "@\($0)" } ?? ""
            let retry = reading.retryAfter.map { " retry=\($0)" } ?? ""
            message += " [\(rule)\(field)\(retry)]"
        }
        #expect(message == sample.message)
    }

    @Test func theAreaHasAMessageForEveryCodeAndEveryMeaning() {
        let readings = Self.samples.map(Self.reading)
        #expect(Set(readings.compactMap(\.code)) == Set(RelayReason.Code.allCases.map(\.rawValue)))
        let meanings = ["done", "retrySoon", "retryLater", "needsLogin", "needsWork", "tooOld", "held", "refused"]
        #expect(Set(readings.map(\.meaning)) == Set(meanings))
    }

    @Test func theReasonsAreaIsWhatTheKitMakes() throws {
        let cases = Self.samples.map { sample in
            RelayVectors.Case(
                sample.name,
                input: ReasonInput(message: sample.message, held: sample.held.map(HeldInput.init)),
                expect: Self.reading(sample)
            )
        }
        try RelayVectors.check(area: "reasons", cases)
    }
}

/// What goes in: a relay's message, and the plan's held pattern when it has one.
private struct ReasonInput: Encodable, Sendable {
    let message: String
    let held: HeldInput?
}

/// A held pattern: the code an answer starts with, and how its words start.
private struct HeldInput: Encodable, Sendable {
    let code: String
    let wordsPrefix: String

    init(_ pattern: RelayReason.Pattern) {
        code = pattern.code.rawValue
        wordsPrefix = pattern.wordsPrefix
    }
}

/// What the kit reads in a message, each part it doesn't have left out, and what the message means.
private struct ReasonReading: Encodable, Sendable {
    let code: String?
    let field: String?
    let limitReached: Bool?
    let meaning: String
    let retryAfter: Int64?
    let rule: String?
    let words: String
}
