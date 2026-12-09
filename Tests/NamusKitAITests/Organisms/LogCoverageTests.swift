import Foundation
import FoundationModels
import NamusKitCore
import Testing
@testable import NamusKitAI

/// Every operation in this kit that asks the model for something, decides or fails writes to the log it's given: at
/// the level docs/KITS.md sets, under "ai", and never with instructions, a prompt, a response or a tool's name.
///
/// The system's model itself needs Apple Intelligence on the machine, so the tests drive what runs without it: a
/// session opened, responses turned away before the framework is asked, a cancelled response, and each kind of failure
/// through the translation every response ends in. A response that succeeds, and loading the model ahead, need the
/// model, so they're left to a device. The tests go through the on-device model, so they sit with the organisms.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let noon = Date(timeIntervalSince1970: 1_800_000_000)

    /// The log every type is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { [noon] in noon })
    }

    /// Words that must never reach a log: the instructions, the prompts, the framework's text and the tool's name.
    let personal = ["alice", "Alice", "secret", "weather", "Summarise"]

    @Test func openingASessionLogsWhatItHasButNotWhatItSays() {
        let model = OnDeviceModel(log: log)
        _ = model.makeSession(instructions: "Summarise Alice's notes.", tools: [WeatherTool()])
        _ = model.makeSession()
        #expect(sink.entries.map(Written.init) == [
            Written(.debug, "ai", "Opened a session with 1 tool(s), with instructions: true"),
            Written(.debug, "ai", "Opened a session with 0 tool(s), with instructions: false")
        ])
        expectNothingPersonal()
    }

    @Test func aResponseWithOptionsOutOfRangeIsAskedForAndTurnedAway() async {
        let session = OnDeviceModel(log: log).makeSession()
        let options = ResponseOptions(temperature: -1)
        await #expect(throws: AIError.unsupportedRequest) {
            try await session.respond(to: "alice's secret", options: options)
        }
        await #expect(throws: AIError.unsupportedRequest) {
            try await session.respond(to: "alice's secret", generating: String.self, options: options)
        }
        await #expect(throws: AIError.unsupportedRequest) {
            try await session.streamResponse(to: "alice's secret", options: options).collect()
        }
        let reason = "an option is out of its range"
        #expect(sink.entries.map(Written.init) == [
            Written(.debug, "ai", "Opened a session with 0 tool(s), with instructions: false"),
            Written(.info, "ai", "Asked for a text response"),
            Written(.warning, "ai", "Turned away a text response: \(reason)"),
            Written(.info, "ai", "Asked for a structured response"),
            Written(.warning, "ai", "Turned away a structured response: \(reason)"),
            Written(.info, "ai", "Asked for a streamed response"),
            Written(.warning, "ai", "Turned away a streamed response: \(reason)")
        ])
        expectNothingPersonal()
    }

    @Test func aCancelledResponseIsADebugLine() async {
        let session = OnDeviceModel(log: log).makeSession()
        let responding = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await session.respond(to: "alice's secret")
        }
        let result = await responding.result
        #expect(throws: AIError.cancelled) { try result.get() }
        #expect(sink.entries.map(Written.init) == [
            Written(.debug, "ai", "Opened a session with 0 tool(s), with instructions: false"),
            Written(.info, "ai", "Asked for a text response"),
            Written(.debug, "ai", "The text response was cancelled")
        ])
        expectNothingPersonal()
    }

    @Test func aFailureTheFrameworkThrowsIsAnErrorWithoutItsText() {
        let guardrail = LanguageModelSession.GenerationError.guardrailViolation(
            .init(debugDescription: "alice's secret words")
        )
        let described = NSError(
            domain: "FoundationModels.LanguageModelError",
            code: -1,
            userInfo: [NSLocalizedDescriptionKey: "alice's secret words"]
        )
        let tool = LanguageModelSession.ToolCallError(tool: WeatherTool(), underlyingError: FixtureError.offline)
        #expect(failure(guardrail, of: .structured) == .guardrailViolation)
        #expect(failure(described, of: .text) == .generationFailed)
        #expect(failure(tool, of: .streamed) == .toolFailed(name: "weather"))

        #expect(sink.entries.map(\.level) == [.error, .error, .error])
        expectEntry(
            .error,
            "ai",
            "A structured response failed with AIError.guardrailViolation, "
                + "from LanguageModelSession.GenerationError.guardrailViolation"
        )
        expectEntry(
            .error,
            "ai",
            "A text response failed with AIError.generationFailed, from FoundationModels.LanguageModelError -1"
        )
        expectEntry(.error, "ai", "A streamed response failed with AIError.toolFailed, from")
        #expect(sink.entries.allSatisfy { $0.date == noon })
        expectNothingPersonal()
    }

    @Test func aFailureTheSessionFindsItselfNamesTheErrorsSafeDetails() {
        #expect(failure(AIError.unavailable(.notEnabled), of: .text) == .unavailable(.notEnabled))
        let limited = AIError.rateLimited(retryAfter: .seconds(3))
        #expect(failure(limited, of: .structured) == limited)
        #expect(failure(AIError.toolFailed(name: "weather"), of: .streamed) == .toolFailed(name: "weather"))
        #expect(sink.entries.map(Written.init) == [
            Written(.error, "ai", "Couldn't give a text response: AIError.unavailable notEnabled"),
            Written(.error, "ai", "Couldn't give a structured response: AIError.rateLimited 3.0 seconds"),
            Written(.error, "ai", "Couldn't give a streamed response: AIError.toolFailed")
        ])
        expectNothingPersonal()
    }

    @Test func aCancellationFromTheFrameworkIsADebugLine() {
        let cancelledTool = LanguageModelSession.ToolCallError(
            tool: WeatherTool(),
            underlyingError: CancellationError()
        )
        #expect(failure(CancellationError(), of: .text) == .cancelled)
        #expect(failure(cancelledTool, of: .streamed) == .cancelled)
        #expect(sink.entries.map(Written.init) == [
            Written(.debug, "ai", "The text response was cancelled"),
            Written(.debug, "ai", "The streamed response was cancelled")
        ])
        expectNothingPersonal()
    }

    // MARK: What doesn't log

    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitAI")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /ai(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

// MARK: - Helpers

extension LogCoverageTests {
    /// `error` as a session of a model given the test's log ends a response of `kind` with it.
    func failure(_ error: any Error, of kind: ResponseKind) -> AIError {
        let model = OnDeviceModel(log: log)
        return OnDeviceSession.failure(
            from: error,
            of: kind,
            availability: { .available },
            log: model.log,
            now: { [noon] in noon }
        )
    }

    /// One entry as a test expects it.
    struct Written: Equatable, CustomStringConvertible {
        let level: LogLevel
        let category: String
        let message: String

        init(_ level: LogLevel, _ category: String, _ message: String) {
            self.level = level
            self.category = category
            self.message = message
        }

        init(_ entry: LogEntry) {
            self.init(entry.level, entry.category, entry.message)
        }

        var description: String {
            "\(level) \(category) \(message)"
        }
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

    /// Expects the test to have logged, every entry to be under the kit's category, and no message to show the
    /// instructions, a prompt, the framework's text or a tool's name.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        for entry in entries {
            #expect(entry.category == "ai", "\(entry.category)", sourceLocation: sourceLocation)
            for text in personal {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under. The sessions an on-device model opens write
    /// under its category.
    static let categories: [String: String] = [
        "OnDeviceModel": "ai"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "AIError": "A value: the error this kit throws, which a session logs by its case and safe details.",
        "GenerativeModel": "A protocol: the on-device model logs what it does.",
        "ModelSession": "A protocol: the on-device model's sessions log every response under the model's category.",
        "ModelAvailability": "A value, read whenever the app likes: a session logs it when it turns a prompt away.",
        "PromptTemplate": "Pure value code: filling a template is string work, and its caller logs what it sends.",
        "ResponseOptions": "A value: a session logs a request whose options are out of range.",
        "ScriptedModel": "A test double: like NamusKitTesting's fakes, it records requests for tests and doesn't log.",
        "TextStream": "A value: the stream a session returns, whose session logs how the response it carries ends."
    ]
}
