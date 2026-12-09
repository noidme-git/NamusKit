import Testing

// MARK: - What doesn't log

extension LogCoverageTests {
    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitNostr")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /nostr(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "Relay": "nostr.relay",
        "RelayPool": "nostr.pool"
    ]

    /// The categories a relay's connection writes under, NamusKitRealtime's own.
    static let connectionCategories: Set<String> = ["realtime", "realtime.opening", "realtime.heartbeat"]

    /// The public types that don't log, and why. Signing, verifying, sealing and wrapping are methods on these
    /// values: pure cryptography and encoding, which throw what went wrong for their callers to log.
    static let silentTypes: [String: String] = [
        "ClientMessage": "A value: a message to a relay, encoded and parsed without side effects.",
        "RelayMessage": "A value: a message from a relay; the relay logs what it does with each.",
        "Event": "A value: a signed event, which verifies itself.",
        "UnsignedEvent": "A value: an event before it's signed.",
        "Filter": "A value: which events a subscription asks for, and its matching.",
        "Subscription": "A stream of updates; the relay and the pool log what they put in it.",
        "SubscriptionUpdate": "A value: one update on a subscription.",
        "PublishOutcome": "A value: what came of a publish, which the relay and the pool log by its code.",
        "RelayReason": "A value: a relay's code and text; logs carry only the code.",
        "NostrError": "A value: the error this kit throws, which the relay and the pool log as they throw it.",
        "PrivateKey": "A value: a secret key, which signs and never shows itself.",
        "PublicKey": "A value: a public key.",
        "SchnorrSignature": "A value.",
        "ConversationKey": "A value: an encryption key between two people, which seals and opens.",
        "GiftWrapping": "Pure cryptography: seals and opens gift wraps, throwing what went wrong for its caller to log."
    ]

    /// Branches that log but that no test here brings about: signing a challenge's response fails only with a broken
    /// key, and a held refusal is forgotten or sent again on its socket only as the credential tests drive it, which
    /// run without a log; a merged subscription's and a relay's reader falling behind are driven by the queue tests.
    static let undriven = [
        "nostr.relay: Couldn't sign a response to <relay>'s challenge with any credential",
        "nostr.relay: Forgot the refusal of <id> from an earlier socket",
        "nostr.relay: Publishing <id> again, now a credential is accepted",
        "nostr.relay: Ignored a verdict on <id>, which isn't being published",
        "nostr.relay: Holding the refusal of <event> until the credentials are settled",
        "nostr.relay: No CLOSE to send for <id>: the connection is closed",
        "nostr.relay: <relay> gave no verdict on <count> credentials",
        "nostr.relay: Event <id> failed (cancelled): its task was cancelled",
        "nostr.relay: A subscription's reader fell behind; dropping its oldest updates",
        "nostr.pool: A merged subscription's reader fell behind; dropping its oldest updates"
    ]
}
