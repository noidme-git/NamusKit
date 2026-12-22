import Foundation
import NamusKitCore
import NamusKitTesting
import Testing

extension LogCoverageTests {
    /// The token an identifier is written as.
    func token(_ identifier: some CustomStringConvertible) -> String {
        redactor.redact(identifier)
    }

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
        let written = sink.entries.filter { $0.category == category }.map { "\($0.level): \($0.message)" }
        #expect(
            found,
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"; it has: \(written)",
            sourceLocation: sourceLocation
        )
    }

    /// Waits until an entry at `level` under `category` holds `fragment`, then expects it.
    func expectEntryEventually(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        _ = await eventually {
            sink.entries.contains { $0.level == level && $0.category == category && $0.message.contains(fragment) }
        }
        expectEntry(level, category, fragment, sourceLocation: sourceLocation)
    }

    /// Expects the test to have logged, every entry to be under one of the kit's categories, and no message to show a
    /// recipient, a text the app passed in, a place's digits, or a run of hex digits as long as part of an identifier.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        let categories = Set(LogCoverage.categories.values)
        for entry in entries {
            #expect(categories.contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
            let message = entry.message.lowercased()
            for personal in ["zebra", "48.85", "48.86", "2.294", "check in now", "time to check in"] {
                #expect(message.contains(personal) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
            // A redacted token holds six hex digits; an identifier in the clear shows more in a row, with a letter
            // among them, which a number, such as a count or a duration, never has.
            let showsIdentifier = entry.message.matches(of: /[0-9a-fA-F]{8,}/).contains { run in
                run.output.contains(where: \.isLetter)
            }
            #expect(showsIdentifier == false, "\(entry.message)", sourceLocation: sourceLocation)
        }
    }
}
