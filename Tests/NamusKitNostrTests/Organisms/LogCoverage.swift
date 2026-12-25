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

    @Test("Every branch no test drives still logs, as the sources say")
    func everyUndrivenBranchIsStillInTheSources() throws {
        let sources = try PublicTypes.sourceText(ofKit: "NamusKitNostr")
        for (fragment, reason) in LogCoverage.undriven {
            #expect(sources.contains(fragment), "No longer in the sources: \(fragment)")
            #expect(reason.isEmpty == false, "\(fragment) has no reason")
        }
    }

    @Test("Every log call in the sources is asserted by a log coverage test, or listed as undriven")
    func everyLogCallIsAssertedOrListed() throws {
        let asserted = try LogCall.assertedText(ofKit: "NamusKitNostr")
        for call in try LogCall.all(inKit: "NamusKitNostr") {
            let isListed = LogCoverage.undriven.keys.contains { $0.contains(call.fragment) }
            #expect(asserted.contains(call.fragment) || isListed, "Neither asserted nor listed as undriven: \(call)")
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "Relay": "nostr.relay",
        "RelayPool": "nostr.pool",
        "BlossomClient": "nostr.blossom",
        "RelayInformationFetcher": "nostr.relay-information",
        "NostrAddressResolver": "nostr.addresses",
        "RelayPoolTransport": "nostr.transport",
        "RelayHealth": "nostr.health",
        "OperatorDocumentSource": "nostr.operator-documents"
    ]

    /// The categories the parts a relay is built on write under: its connection's, NamusKitRealtime's own, and its
    /// write budget's, NamusKitAPI's.
    static let connectionCategories: Set<String> = [
        "realtime", "realtime.opening", "realtime.heartbeat", "api.write-budget"
    ]

    /// The public types that don't log, and why. Signing, verifying, sealing and wrapping are methods on these
    /// values: pure cryptography and encoding, which throw what went wrong for their callers to log.
    static let silentTypes: [String: String] = [
        "ClientMessage": "A value: a message to a relay, encoded and parsed without side effects.",
        "RelayMessage": "A value: a message from a relay; the relay logs what it does with each.",
        "Event": "A value: a signed event, which verifies itself.",
        "UnsignedEvent": "A value: an event before it's signed.",
        "Filter": "A value: which events a subscription asks for, and its matching.",
        "FilterPlan": "A value: filters split to a relay's limits; the pool logs the fetches it plans.",
        "FetchPage": "A value: one page of a fetch, which the pool logs by its counts.",
        "FetchCursor": "A value: where a fetch stopped, read from text; the pool logs a cursor it refuses.",
        "ReadCursor": "A store of where reading got to; the relay logs when it moves on, never the dates it keeps.",
        "CountResult": "A value: a relay's count, which the pool logs by how many relays answered, never the number.",
        "Subscription": "A stream of updates; the relay and the pool log what they put in it.",
        "SubscriptionUpdate": "A value: one update on a subscription.",
        "PublishOutcome": "A value: what came of a publish, which the relay and the pool log by its code.",
        "PublishPlan": "A value: how to publish an event; the pool logs the verdict it reaches under it.",
        "PublishVerdict": "A value: what a plan's answers mean, which the pool logs by its case and code.",
        "PublishResult": "A value: the answers and the verdict, which the pool logs as it gives them.",
        "RelayService": "A seam: where code publishes and reads; the pool behind it logs, and so do its callers.",
        "InMemoryRelay": "A stand-in for a relay in tests and previews, whose answers the code under test logs.",
        "RelayReason": "A value: a relay's code and text; logs carry only the code.",
        "RelayCredential": "A value: a key to present, and its proof tags; the relay logs what comes of its logins.",
        "LoginContext": "A value: what one login answers, given to a credential's proof tags.",
        "OtherFrame": "A value: a relay's message of a type this kit doesn't read, which the relay passes on.",
        "NostrError": "A value: the error this kit throws, which the relay and the pool log as they throw it.",
        "PrivateKey": "A value: a secret key, which signs and never shows itself.",
        "KeySecurity": "A value: what a key backup says of how its key was handled (NIP-49).",
        "PublicKey": "A value: a public key.",
        "SchnorrSignature": "A value.",
        "ConversationKey": "A value: an encryption key between two people, which seals and opens.",
        "NostrEntity": "A value: a link to a person, an event or an address, which reads and writes its NIP-19 text.",
        "PersonKeys": "A value: how the app's people map to keys, through the app's own closures or npubs.",
        "NostrSigner": "A seam: what signs and seals; the caller logs a signer's failure, which it throws.",
        "SignerError": "A value: why a signer didn't answer, which the caller logs by its case.",
        "LocalSigner": "Pure cryptography: signs, seals and opens with a key in memory, throwing what went wrong.",
        "HTTPAuthorization": "A value: a request's credential, signed through the signer, which throws for its caller.",
        "ListEvent": "A codec: reads and writes a list through the signer, throwing what went wrong for its caller.",
        "VanishScope": "A value: the relays a request to vanish names.",
        "DeletionTarget": "A value: an event or an address a deletion takes down.",
        "GiftWrapping":
            "Pure cryptography: seals and opens gift wraps, throwing what went wrong for its caller to log.",
        "RelayInformation": "A value: what a relay says about itself; the fetcher logs what it reads.",
        "RelayLimits": "A value: a relay's limits, read and written as its information document says them.",
        "NostrAddress": "A value: a name at a domain, read from text; the resolver logs its lookups.",
        "ProofOfWork": "Maths: mines and scores NIP-13 work; its caller logs what came of it.",
        "CurrentEvents": "A value: the latest version of each thing; the code that applies events logs what changed.",
        "RelayHealthPolicy": "A value: how long relays rest and pause; the health logs each rest and pause it decides.",
        "ReportEvent": "A codec: a report read from and written to its event, throwing what went wrong for its caller.",
        "LabelEvent": "A codec: labels read from and written to their event, throwing what went wrong for its caller.",
        "ContentWarningTag": "A value: an event's warning that its content may be sensitive, and why."
    ]

    /// The logging lines that no test brings about, as they're written in the sources, each with the reason. Each
    /// holds the longest piece of literal text of its line's message, which is how ``LogCall`` knows the line.
    static let undriven: [String: String] = [
        "Couldn't keep the requests in the journal": "Signed events and relays' URLs always encode as JSON."
    ]
}
