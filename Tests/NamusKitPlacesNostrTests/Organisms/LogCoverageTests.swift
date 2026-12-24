import Foundation
import NamusKitCore
import Testing

/// The kit's logging, checked against its sources: every public type either logs under its category or is listed as
/// silent with its reason, so a new type can't arrive without a decision. The types that log are driven with a log over
/// an in-memory sink, in the extensions beside this file, which check the entries they write, at the level docs/KITS.md
/// sets, and that no personal data gets through.
///
/// The check reads the whole kit, and its services are organisms, so it sits with them.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))

    /// The log every type is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    /// The token a redacted identifier is written as.
    func token(_ identifier: String) -> String {
        redactor.redact(identifier)
    }

    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitPlacesNostr")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /places-nostr(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

// MARK: - Helpers

extension LogCoverageTests {
    /// Expects an entry at `level` under `category` whose message holds `fragment`.
    func expectEntry(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(
            found,
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    /// The entries whose message holds `fragment`, in the order they were written.
    func entries(saying fragment: String) -> [LogEntry] {
        sink.entries.filter { $0.message.contains(fragment) }
    }

    /// Expects the test to have logged, every entry to be under this kit's categories or those of the NamusKitNostr
    /// types it writes through, and no message to show any of `hidden`.
    func expectNothingPersonal(hiding hidden: [String], sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        let categories = Set(LogCoverage.categories.values).union(LogCoverage.underlyingCategories)
        for entry in entries {
            #expect(categories.contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
            for text in hidden {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}
