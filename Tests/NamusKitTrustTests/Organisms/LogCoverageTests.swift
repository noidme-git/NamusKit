import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitTrust
import Testing

/// The trust book writes to the log it's given: at the level docs/KITS.md sets, under "trust.book", with counts, what
/// it found in the book and the sources that dropped out, and never a person's identifier, even redacted, or a mark's
/// words. The kit's values are silent.
///
/// The tests drive ``TrustBook`` over scripted sources, so they sit with the organisms.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let clock = ManualClock(startDate: Samples.now)

    /// The log every book is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    /// A book for ``Samples/myself`` over `sources`, on the test's clock, writing to the test's log.
    func makeBook(_ sources: [any TrustSource]) -> TrustBook {
        TrustBook(
            me: Samples.myself,
            sources: sources,
            policy: TrustPolicy(operators: [Samples.support], trustedIssuers: [Samples.issuer]),
            clock: clock,
            now: { [clock] in clock.date },
            log: log
        )
    }

    @Test func aBookLogsWhatItAsksFindsKeepsAndForgets() async {
        let contacts = ScriptedSource(knowing: [
            Samples.friend: TrustSignals(distance: 1),
            Samples.stranger: TrustSignals(marks: [Samples.phoneMark()])
        ])
        let book = makeBook([contacts])
        var registry = Registry()
        book.register(into: &registry)

        _ = await book.assessments(of: [Samples.friend, Samples.stranger])
        _ = await book.assessment(of: Samples.friend)
        await book.invalidate(Samples.friend)
        _ = await book.assessments(of: [Samples.friend, Samples.stranger])
        _ = await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore()).run()

        #expect(sink.entries.map(Written.init) == [
            Written(.info, "Asking 1 of 1 source(s) about 2 of 2; 0 found in the book"),
            Written(.debug, "Kept 2 of 2 answer(s) for 3600.0 seconds"),
            Written(.debug, "Answered 1 from the book, asking no source"),
            Written(.debug, "Forgot one person's answers"),
            Written(.info, "Asking 1 of 1 source(s) about 1 of 2; 1 found in the book"),
            Written(.debug, "Kept 1 of 1 answer(s) for 3600.0 seconds"),
            Written(.info, "Wiped the book: 2 kept answer(s) removed")
        ])
        expectNothingPersonal()
    }

    @Test func aBookLogsEachSourceThatDropsOutKeepsTheOthersAndAsksOnlyItAgain() async {
        let failing = ScriptedSource(.fail(.unavailable))
        let hanging = ScriptedSource(.hang)
        let contacts = ScriptedSource(knowing: [Samples.friend: TrustSignals(distance: 1)])
        let book = makeBook([failing, hanging, contacts])

        async let answer = book.assessment(of: Samples.friend)
        #expect(await eventually {
            let asked = (await failing.asked.count, await hanging.asked.count, await contacts.asked.count)
            return asked == (1, 1, 1)
        })
        #expect(await eventually { clock.pendingWaits == [.seconds(5)] })
        clock.advance(by: .seconds(5))
        _ = await answer
        await hanging.set(.answer)
        _ = await book.assessment(of: Samples.friend)

        #expect(sink.entries.map(Written.init) == [
            Written(.info, "Asking 3 of 3 source(s) about 1 of 1; 0 found in the book"),
            Written(.warning, "Left source 0 out of this answer: it failed with TrustError.unavailable"),
            Written(.warning, "Left source 1 out of this answer: no answer within 5.0 seconds"),
            Written(.debug, "Kept 1 of 3 answer(s) for 3600.0 seconds"),
            Written(.info, "Asking 2 of 3 source(s) about 1 of 1; 0 found in the book"),
            Written(.warning, "Left source 0 out of this answer: it failed with TrustError.unavailable"),
            Written(.debug, "Kept 1 of 2 answer(s) for 3600.0 seconds")
        ])
        expectNothingPersonal()
    }

    @Test func aBookLogsAQuestionCancelledWhileItsSourceWorks() async {
        let hanging = ScriptedSource(.hang)
        let book = makeBook([hanging])

        // A child task, so the suite's time limit cancels the question with the test if the book stops honouring
        // cancellation, rather than the run hanging on it.
        await withTaskGroup(of: Void.self) { group in
            group.addTask { _ = await book.assessment(of: Samples.friend) }
            #expect(await eventually { await hanging.asked.count == 1 })
            group.cancelAll()
        }

        #expect(sink.entries.map(Written.init) == [
            Written(.info, "Asking 1 of 1 source(s) about 1 of 1; 0 found in the book"),
            Written(.debug, "Left source 0 out of this answer: the question was cancelled"),
            Written(.debug, "Kept 0 of 1 answer(s) for 3600.0 seconds")
        ])
        expectNothingPersonal()
    }

    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitTrust")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /trust(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

// MARK: - Support

extension LogCoverageTests {
    /// An entry as the tests compare it: its level and message, under the book's category.
    struct Written: Equatable, CustomStringConvertible {
        let level: LogLevel
        let category: String
        let message: String

        init(_ level: LogLevel, _ message: String) {
            self.level = level
            category = "trust.book"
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

    /// Checks that something was written, and that no entry shows a person's identifier, as it is or redacted, or a
    /// mark's identifier or words.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let people = [
            Samples.myself, Samples.support, Samples.issuer, Samples.otherIssuer,
            Samples.friend, Samples.friendOfFriend, Samples.stranger
        ]
        let mark = Samples.phoneMark()
        let personal = people.map(\.rawValue) + people.map { redactor.redact($0) } + [mark.id.rawValue, mark.checked]
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        for entry in entries {
            for text in personal {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "TrustBook": "trust.book"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "VerificationMark": "A value: a mark's words and people are personal, and the book logs only counts.",
        "TrustSignals": "A value: merging is pure, and the book logs how many people it merged answers for.",
        "TrustAssessment": "A value: what the book hands the app, which it never logs.",
        "TrustError": "A value: the error a source throws, which the book logs by its case as the source drops out.",
        "TrustPolicy": "Pure value code: it weighs signals, and the book that calls it logs.",
        "TrustGraph": "Pure value code: a bounded search, and whoever calls it logs.",
        "TrustSource": "A protocol: the seam the book asks through, logging each source that drops out by its place.",
        "ClosureTrustSource": "An adapter: the app's closure logs what it does, and the book what it asks."
    ]
}
