import Foundation
import NamusKitCore
import Testing

extension LogCoverageTests {
    /// The token an identifier is written as.
    func token(_ identifier: UUID) -> String {
        redactor.redact(identifier)
    }

    /// Waits, without sleeping, until `condition` holds: it lets other tasks run between checks, up to a bound.
    func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<10_000 {
            if condition() { return true }
            await Task.yield()
        }
        return condition()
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
        #expect(
            found,
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    /// Expects the test to have logged, every entry to be under one of the kit's categories, and no message to show
    /// the people's handle or names, or a run of hex digits as long as part of a call's identifier or a push token.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        let categories = Set(LogCoverage.categories.values)
        for entry in entries {
            #expect(categories.contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
            let isPersonal = entry.message.lowercased().contains("zebra")
            #expect(isPersonal == false, "\(entry.message)", sourceLocation: sourceLocation)
            // A redacted token holds six hex digits; an identifier or a token in the clear shows more in a row, with a
            // letter among them, which a number, such as a count or a duration, never has.
            let showsIdentifier = entry.message.matches(of: /[0-9a-fA-F]{8,}/).contains { run in
                run.output.contains(where: \.isLetter)
            }
            #expect(showsIdentifier == false, "\(entry.message)", sourceLocation: sourceLocation)
        }
    }
}
