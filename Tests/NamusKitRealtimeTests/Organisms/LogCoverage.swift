import Testing

// MARK: - What doesn't log

extension LogCoverageTests {
    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitRealtime")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.allCategories {
            #expect(category.wholeMatch(of: /realtime(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }

    @Test("Every branch no test drives still logs, as the sources say")
    func everyUndrivenBranchIsStillInTheSources() throws {
        let sources = try PublicTypes.sourceText(ofKit: "NamusKitRealtime")
        for (fragment, reason) in LogCoverage.undriven {
            #expect(sources.contains(fragment), "No longer in the sources: \(fragment)")
            #expect(reason.isEmpty == false, "\(fragment) has no reason")
        }
    }

    @Test("Every log call in the sources is asserted by a log coverage test, or listed as undriven")
    func everyLogCallIsAssertedOrListed() throws {
        let asserted = try LogCall.assertedText(ofKit: "NamusKitRealtime")
        for call in try LogCall.all(inKit: "NamusKitRealtime") {
            let isListed = LogCoverage.undriven.keys.contains { $0.contains(call.fragment) }
            #expect(asserted.contains(call.fragment) || isListed, "Neither asserted nor listed as undriven: \(call)")
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "WebSocketConnection": "realtime",
        "URLSessionWebSocketConnector": "realtime.connector",
        "SystemNetworkMonitor": "realtime.network"
    ]

    /// Every category the kit writes under: the public types' own, and those of the parts a connection runs, each
    /// socket's opening and its pings.
    static let allCategories = Set(categories.values).union(["realtime.opening", "realtime.heartbeat"])

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "RealtimeError": "A value: the error this kit throws, which the connection logs by its description.",
        "SocketMessage": "A value: a message, whose content is never logged; the connection logs its kind.",
        "NetworkPath": "A value: the connection and the system monitor log its kind, never its identifier.",
        "NetworkMonitor": "A protocol: the system monitor logs what it sees.",
        "SocketAuthenticator": "A protocol: the connection logs each authentication's outcome.",
        "WebSocket": "A protocol: the connection logs what happens on each socket.",
        "WebSocketConnector": "A protocol: the connection logs each opening; the URLSession connector logs its own.",
        "PendingSocket": "Passes an authenticator's calls through to its socket; the connection logs the outcome.",
        "ScriptedNetworkMonitor": "A stand-in for tests and previews: fakes don't log.",
        "ScriptedServer": "A stand-in for tests and previews: fakes don't log.",
        "ScriptedSocket": "A stand-in for tests and previews: fakes don't log."
    ]

    /// The logging lines that no test brings about, as they're written in the sources, each with the reason. Each
    /// holds the longest piece of literal text of its line's message, which is how ``LogCall`` knows the line.
    static let undriven: [String: String] = [
        #"Turned a message away: the connection is closed"#: """
            The connection turns a message away as closed only when it closes between `send(_:)` checking its state \
            and queueing the message, which run in one turn of its actor.
            """,
        #"redirect on a socket's handshake"#: "Only a real server's handshake can answer with a redirect.",
        #"Closed a socket from an attempt given up on meanwhile"#: """
            Giving up on an attempt cancels its opening, which then ends as cancelled: only an opening that has \
            already succeeded, with its result on its way to the connection's actor as the connection gives it up, \
            gets here, and no test can hold a result between a task and an actor.
            """
    ]
}
