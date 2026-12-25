import Foundation
import NamusKitCore
import NamusKitModeration
import NamusKitModerationUI
import NamusKitUI
import SwiftUI
import Testing

/// Filing writes to the log it's given: under "moderation-ui.filing", a report filed, refused or failed, by the
/// error's case, never the reason, the details or the subject. The content gate writes nothing, and the form's
/// reasons are pure value code.
///
/// So the kit's coverage starts with the list of every public type, either among the types that log, with the
/// categories it writes under, or silent, with the reason it doesn't log, checked against the sources, so a new type
/// can't arrive without a decision. The tests drive ``ReportFiling`` over a desk, so they sit with the organisms.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()

    /// The log filing is given: every level, under the app's category, which filing replaces with its own.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: Redactor(salt: Data(0..<32)), now: {
            .distantPast
        })
    }

    @Test("Every public type either logs under its categories, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let logging = Set(LogCoverage.loggingTypes.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(try PublicTypes.declared(inKit: "NamusKitModerationUI") == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for (type, categories) in LogCoverage.loggingTypes {
            #expect(categories.isEmpty == false, "\(type) names no category")
        }
    }

    @Test("Filing logs a report filed, refused or failed, by the error's case, never the report or its subject")
    func filingEntries() async throws {
        let fixture = try FilingFixture(log: log)
        let itemID = try #require(ContentID(rawValue: "zebra-item"))
        let item = ReportSubject.item(itemID, owner: PersonID(rawValue: "zebra"))
        let message = ReportSubject.message(
            try #require(ContentID(rawValue: "zebra-message")),
            in: try #require(ContentID(rawValue: "zebra-chat")),
            author: try #require(PersonID(rawValue: "zebra-author"))
        )
        let tooLong = String(repeating: "zebra ", count: 400)

        await #expect(throws: ModerationError.storeFailed) {
            try await fixture.filing.file(item, reasonID: "spam", details: "zebra words")
        }
        try await fixture.desk.start()
        try await fixture.filing.file(item, reasonID: "spam", details: "zebra words")
        await #expect(throws: ModerationError.unknownReason) {
            try await fixture.filing.file(message, reasonID: "fake", details: "zebra words")
        }
        await #expect(throws: ModerationError.unknownReason) {
            try await fixture.filing.file(item, reasonID: "", details: "")
        }
        await #expect(throws: ModerationError.invalidReport) {
            try await fixture.filing.file(message, reasonID: "rude", details: tooLong)
        }

        #expect(sink.entries.map(Written.init) == [
            Written(.error, "Couldn't file a report: ModerationError.storeFailed"),
            Written(.info, "Filed a report"),
            Written(.warning, "A report was refused: ModerationError.unknownReason"),
            Written(.warning, "A report was refused: ModerationError.unknownReason"),
            Written(.warning, "A report was refused: ModerationError.invalidReport")
        ])
        for entry in sink.entries {
            for personal in ["zebra", "spam", "Spam", "fake", "Fake", "rude", "Rude"] {
                #expect(entry.message.contains(personal) == false, "\(entry.message)")
            }
        }
    }

    @Test("The content gate writes nothing, whatever the policy decided")
    @MainActor
    func gateIsSilent() {
        let visibilities: [ContentVisibility] = [.show, .hide(.blocked), .warn(ContentWarning(source: .operator))]
        for visibility in visibilities {
            let renderer = ImageRenderer(
                content: Color.primary.frame(width: 4, height: 4).contentGate(visibility).log(log)
            )
            _ = renderer.cgImage
        }
        #expect(sink.entries.isEmpty)
    }

    /// An entry as the tests compare it: its level, category and message.
    struct Written: Equatable, CustomStringConvertible {
        let level: LogLevel
        let category: String
        let message: String

        init(_ level: LogLevel, _ message: String) {
            self.level = level
            category = "moderation-ui.filing"
            self.message = message
        }

        init(_ entry: LogEntry) {
            level = entry.level
            category = entry.category
            message = entry.message
        }

        var description: String {
            "\(level) \(category): \(message)"
        }
    }
}
