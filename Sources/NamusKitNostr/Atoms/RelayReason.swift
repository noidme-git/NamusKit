import Foundation

/// Why a relay accepted or refused an event, or closed a subscription: its message, and the machine-readable code
/// at its start (NIP-01), such as `rate-limited: slow down`.
///
/// Ask ``meaning(held:)`` what an answer means for the event, the one table of it; a ``RelayPool`` publishing under a
/// ``PublishPlan`` asks it for each relay's answer. The ``message`` is the relay's own text, for diagnostics.
///
/// A relay may end its message with the rule that refused the event, in brackets: `[ruleid]`, or `[ruleid@field]`
/// naming the field it found a problem in, and then how many whole seconds to wait before sending again, from 1 to
/// 2^31 − 1, `[ruleid retry=N]`:
///
/// ```text
/// invalid: phone numbers aren't allowed [content.phone@content]
/// rate-limited: slow down [rate.network retry=3]
/// ```
///
/// ``ruleRef`` and ``retryAfter`` read them, so an app can word a refusal in its own language rather than show the
/// relay's.
public struct RelayReason: Sendable, Hashable {
    /// The machine-readable codes relays start their messages with: NIP-01's and NIP-42's, and the two relays commonly
    /// use beside them for an event they'll never take, `replaced:` and `deleted:`.
    public enum Code: String, Sendable, Hashable, CaseIterable {
        /// The relay already has the event. It comes with an acceptance: the event is there.
        case duplicate
        /// The event lacks the proof of work the relay asks for (NIP-13).
        case proofOfWork = "pow"
        /// The relay refuses this author or client.
        case blocked
        /// Too many writes or subscriptions too fast: try again later, more slowly.
        case rateLimited = "rate-limited"
        /// The event or request breaks the protocol, such as an event dated too far in the future.
        case invalid
        /// The relay's policy doesn't allow this, whoever asks, such as a relay that only serves its members.
        case restricted
        /// The relay ignored the event, an ephemeral one no one was listening to (NIP-01): it comes with a refusal, so the
        /// relay neither keeps the event nor passes it on.
        case muted = "mute"
        /// The relay failed.
        case error
        /// The relay wants credentials on this socket first (NIP-42). Its code is `auth-required`.
        case credentialRequired = "auth-required"
        /// The relay doesn't support what was asked of it.
        case unsupported
        /// The relay keeps a newer version of the event's thing, of a replaceable or addressable kind (NIP-01), so it
        /// never takes this one.
        case replaced
        /// The event's author asked relays to delete it (NIP-09), so the relay never takes it again.
        case deleted
    }

    /// What an answer means for the event it answers, as ``RelayReason/meaning(held:)`` reads it.
    public enum Meaning: Sendable, Hashable {
        /// The relay has the event: it was accepted, or the relay had it already.
        case done
        /// The relay takes no more writes for a moment: send it again within seconds, after
        /// ``RelayReason/retryAfter`` when the relay gives it.
        case retrySoon
        /// The relay failed, or gave no answer: send it again later.
        case retryLater
        /// The relay wants a login first (NIP-42).
        case needsLogin
        /// The relay wants more proof of work on the event (NIP-13).
        case needsWork
        /// The event's date is too old for the relay: make it again, with the present date.
        case tooOld
        /// The relay keeps the event, but holds it back, as for review: sending it again changes nothing.
        case held
        /// The relay won't take the event, however often it's sent.
        case refused
    }

    /// An answer that means the relay holds the event back, such as for review: a code, and how the words after it
    /// start.
    ///
    /// ```swift
    /// let held = RelayReason.Pattern(code: .restricted, wordsStartingWith: "held")
    /// RelayReason("restricted: held for review").meaning(held: held)   // .held
    /// ```
    public struct Pattern: Sendable, Hashable {
        /// The code the answer starts with.
        public var code: Code

        /// How the answer's words start, after its code, as the relay writes them: letter case counts.
        public var wordsPrefix: String

        /// A pattern for answers with `code` whose words start with `prefix`.
        ///
        /// - Parameters:
        ///   - code: The code the answer starts with, such as ``Code/restricted``.
        ///   - prefix: How the words after the code start, such as `held`.
        public init(code: Code, wordsStartingWith prefix: String) {
            self.code = code
            wordsPrefix = prefix
        }

        /// Whether `reason` starts with the pattern's code and words.
        func matches(_ reason: RelayReason) -> Bool {
            reason.code == code && reason.words.hasPrefix(wordsPrefix)
        }
    }

    /// The rule a relay names at the end of its message, in brackets, as the one that refused the event:
    /// `[content.phone@content]`.
    public struct RuleRef: Sendable, Hashable {
        /// The rule's ID: lower-case letters, digits, dots and hyphens, such as `content.phone`.
        public let rule: String

        /// The field the rule found a problem in, a tag's name or `content`, or `nil` when it names none.
        public let field: String?

        /// A rule naming `rule` and, if it has one, `field`.
        ///
        /// - Parameters:
        ///   - rule: The rule's ID, such as `content.phone`.
        ///   - field: The field it names, such as `content`, or `nil`.
        public init(rule: String, field: String? = nil) {
            self.rule = rule
            self.field = field
        }

        /// Whether the rule is a quota, `quota` or `quota.` and more, such as `quota.new-per-day`: the author has
        /// reached a limit, which sending the event again soon doesn't lift.
        public var isLimitReached: Bool {
            rule == Self.quota || rule.hasPrefix(Self.quota + ".")
        }

        /// The rule that judges an event's date against the oldest a relay accepts.
        static let datesPast = "dates.past"

        /// The rule, and the start of the rules, that count what an author may publish.
        static let quota = "quota"
    }

    /// The relay's whole message, as it sent it. It's the relay's own text: show or log it only when the app trusts
    /// the relay to put nothing personal in it.
    public let message: String

    /// Creates a reason from a relay's message.
    public init(_ message: String) {
        self.message = message
    }

    /// The machine-readable code the message starts with, or `nil` when it starts with none this kit knows.
    public var code: Code? {
        guard let colon = message.firstIndex(of: ":") else { return nil }
        let prefix = message[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
        return Code(rawValue: prefix)
    }

    /// The rule the message ends with, in brackets, or `nil` when it ends with none.
    ///
    /// Only the bracketed group that ends the message counts, after a space, and only in a message that starts with a
    /// ``code``. Words that don't keep to the form, such as `[Docs]` or `[a, b]`, are words, not a rule.
    public var ruleRef: RuleRef? {
        ending?.ruleRef
    }

    /// How long the relay asks the client to wait before sending again, from the `retry=N` the rule ends with, in
    /// whole seconds, or `nil` when it gives none.
    ///
    /// `N` is read as relays write it: from 1 to 2^31 − 1 seconds, in decimal digits with no leading zero. Brackets
    /// with any other wait, such as `retry=0`, `retry=03` or `retry=2147483648`, are words, with no rule and no wait.
    /// So the wait is never none, which would send again at once, over and over, and never longer than a clock can
    /// sleep.
    public var retryAfter: Duration? {
        ending?.retryAfter
    }

    /// What the answer means for the event, the one table of it:
    ///
    /// | Answer | Meaning |
    /// |---|---|
    /// | `duplicate:` | ``Meaning/done`` |
    /// | The plan's held pattern, such as `restricted: held …` | ``Meaning/held`` |
    /// | A rule `[dates.past]` | ``Meaning/tooOld`` |
    /// | A quota rule, ``RuleRef/isLimitReached`` | ``Meaning/refused`` |
    /// | `rate-limited:` | ``Meaning/retrySoon`` |
    /// | `auth-required:` | ``Meaning/needsLogin`` |
    /// | `pow:` | ``Meaning/needsWork`` |
    /// | `restricted:`, `blocked:`, `invalid:`, `unsupported:`, `mute:` | ``Meaning/refused`` |
    /// | `replaced:` (a newer version is kept), `deleted:` (its author deleted it) | ``Meaning/refused`` |
    /// | `error:`, or no code this kit knows | ``Meaning/retryLater`` |
    ///
    /// The rows are read from the top: a held answer is held although its code is `restricted:`, an event too old for
    /// the relay's dates is to be made again although its code is `invalid:`, and a quota is refused although its code
    /// may be `rate-limited:`. An acceptance (OK `true`) is always done, and no answer, a timeout or a failed socket is
    /// retried later, whatever the reason; ``PublishVerdict`` follows this table for each relay.
    ///
    /// - Parameter held: The answer that means the relay holds the event back, as ``PublishPlan/heldAnswer`` gives;
    ///   `nil` when no answer means that.
    public func meaning(held: Pattern?) -> Meaning {
        if code == .duplicate {
            return .done
        }
        if let held, held.matches(self) {
            return .held
        }
        return ruleRef.flatMap(Self.meaning(of:)) ?? codeMeaning
    }

    /// What `rule` alone means, whatever the code: `nil` for a rule that leaves the meaning to the code.
    private static func meaning(of rule: RuleRef) -> Meaning? {
        if rule.rule == RuleRef.datesPast {
            return .tooOld
        }
        return rule.isLimitReached ? .refused : nil
    }

    /// What the code alone means.
    private var codeMeaning: Meaning {
        switch code {
        case .duplicate: return .done
        case .rateLimited: return .retrySoon
        case .credentialRequired: return .needsLogin
        case .proofOfWork: return .needsWork
        case .restricted, .blocked, .invalid, .unsupported, .muted, .replaced, .deleted: return .refused
        case .error, nil: return .retryLater
        }
    }

    /// The words after the code, without the space before them or the rule that ends the message; the whole message
    /// when it has no code.
    var words: Substring {
        guard code != nil, let colon = message.firstIndex(of: ":") else { return message[...] }
        let end = ending?.wordsEnd ?? message.endIndex
        return message[message.index(after: colon)..<end].drop { $0 == " " }
    }

    /// The bracketed group that ends the message, read as the reason grammar has it: `[ruleid]`, `[ruleid@field]`, and
    /// either followed by ` retry=N`.
    private var ending: Ending? {
        guard code != nil, message.last == "]", let open = message.lastIndex(of: "["),
              open > message.startIndex, message[message.index(before: open)] == " " else {
            return nil
        }
        let inside = message[message.index(after: open)..<message.index(before: message.endIndex)]
        let parts = inside.split(separator: " ", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), let ruleRef = Self.ruleRef(parts[0]) else { return nil }
        var retryAfter: Duration?
        if parts.count == 2 {
            guard parts[1].hasPrefix(Self.retryElement),
                  let seconds = Self.retrySeconds(parts[1].dropFirst(Self.retryElement.count)) else {
                return nil
            }
            retryAfter = .seconds(seconds)
        }
        return Ending(ruleRef: ruleRef, retryAfter: retryAfter, wordsEnd: message.index(before: open))
    }

    /// The seconds `text` gives a wait, as relays write them: a whole number from 1 to `mostRetrySeconds`, in decimal
    /// digits with no leading zero; `nil` for any other text, `0` among them, which a relay never writes.
    private static func retrySeconds(_ text: Substring) -> Int? {
        guard text.first != "0", let seconds = DecimalDigits.decode(text),
              (1...mostRetrySeconds).contains(seconds) else {
            return nil
        }
        return seconds
    }

    /// The longest wait a relay writes, 2^31 − 1 seconds: the largest number every client's integer holds, and a wait
    /// any clock can sleep.
    private static let mostRetrySeconds = Int(Int32.max)

    /// The bracketed group that ends a message: its rule, the wait it asks for, and where the words before it end.
    private struct Ending {
        let ruleRef: RuleRef
        let retryAfter: Duration?
        let wordsEnd: String.Index
    }

    /// What starts the element that gives the wait, after the rule.
    private static let retryElement = "retry="

    /// The rule `text` names, `ruleid` or `ruleid@field`, or `nil` when it isn't one.
    private static func ruleRef(_ text: Substring) -> RuleRef? {
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), isRuleID(parts[0]) else { return nil }
        guard parts.count == 2 else { return RuleRef(rule: String(parts[0])) }
        guard isField(parts[1]) else { return nil }
        return RuleRef(rule: String(parts[0]), field: String(parts[1]))
    }

    /// Whether `text` is a rule's ID: one or more lower-case letters, digits, dots and hyphens.
    private static func isRuleID(_ text: Substring) -> Bool {
        !text.isEmpty && text.utf8.allSatisfy { isLowercaseOrDigit($0) || $0 == UInt8(ascii: ".") || $0 == hyphen }
    }

    /// Whether `text` is a field's name: one or more lower-case letters, digits, underscores and hyphens.
    private static func isField(_ text: Substring) -> Bool {
        !text.isEmpty && text.utf8.allSatisfy { isLowercaseOrDigit($0) || $0 == UInt8(ascii: "_") || $0 == hyphen }
    }

    /// The hyphen, which rule IDs and fields may both hold.
    private static let hyphen = UInt8(ascii: "-")

    /// Whether `byte` is an ASCII lower-case letter or digit.
    private static func isLowercaseOrDigit(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte) || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
    }
}

extension RelayReason: CustomStringConvertible {
    /// The code alone, such as `rate-limited`, or `no code`: safe to log, unlike the relay's message.
    public var description: String {
        code?.rawValue ?? "no code"
    }
}
