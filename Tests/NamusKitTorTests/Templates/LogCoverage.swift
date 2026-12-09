import NamusKitCore
import Synchronization
import Testing

// MARK: - What doesn't log

extension LogCoverageTests {
    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitTor")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.allCategories {
            #expect(category.wholeMatch(of: /tor(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }

    @Test("Every log call in the sources is asserted by a log coverage test")
    func everyLogCallIsAsserted() throws {
        let asserted = try LogCall.assertedText(ofKit: "NamusKitTor")
        let calls = try LogCall.all(inKit: "NamusKitTor")
        #expect(calls.isEmpty == false)
        for call in calls {
            #expect(asserted.contains(call.fragment), "Not asserted: \(call)")
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "EmbeddedTorClient": "tor",
        "TorSessions": "tor.sessions",
        "PrivateNetwork": "tor.network"
    ]

    /// Every category the kit writes under.
    static let allCategories = Set(categories.values)

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "TorState": "A value: the client logs each move to another state by the state's name, never its route.",
        "TorError": "A value: whoever reports it logs its case and, for a failed start, the engine's code.",
        "TorRoute": "A value: the proxy's address, which no log carries; making a configuration from it is pure.",
        "SOCKSProxy": "A value: an address, which no log carries.",
        "TorEngineStatus": "A value: the client logs the progress it reads from it.",
        "RoutedSession": "A value: the sessions log the path when it changes.",
        "BootstrapPolicy": "A value: the client logs the timeouts and restarts it decides on.",
        "RoutingPolicy": "A value: the sessions log the path and the refusals it decides on.",
        "TorClient": """
            A protocol: the embedded client logs what it does; its `route()` only waits on the state stream, and the \
            sessions log what the wait ends in.
            """,
        "TorEngine": "A protocol: the seam to a Tor library, which the embedded client logs its calls to.",
        "InMemoryTorClient": "A stand-in for tests and previews: fakes don't log."
    ]
}

// MARK: - Checks

extension LogCoverageTests {
    /// A setting a test flips between requests.
    final class Flag: Sendable {
        private let value: Mutex<Bool>
        init(_ value: Bool) { self.value = Mutex(value) }
        var isOn: Bool {
            get { value.withLock { $0 } }
            set { value.withLock { $0 = newValue } }
        }
    }

    /// Expects an entry at `level` under `category` whose message contains `text`.
    func expectEntry(
        _ sink: InMemoryLogSink,
        _ level: LogLevel,
        _ category: String,
        _ text: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(
            sink.entries.contains { $0.level == level && $0.category == category && $0.message.contains(text) },
            "No \(String(describing: level)) entry under \(category) says \"\(text)\"",
            sourceLocation: sourceLocation
        )
    }

    /// Expects the test to have logged, every entry to be under one of the kit's categories, and no message to carry
    /// the data directory, the proxy's address or port, or the isolation key.
    func expectNothingPersonal(_ sink: InMemoryLogSink, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(sink.entries.isEmpty == false, sourceLocation: sourceLocation)
        for entry in sink.entries {
            #expect(
                LogCoverage.allCategories.contains(entry.category),
                "\(entry.category)",
                sourceLocation: sourceLocation
            )
            for text in Self.personalText {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}
