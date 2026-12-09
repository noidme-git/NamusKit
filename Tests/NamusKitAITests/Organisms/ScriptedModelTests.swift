import FoundationModels
import Testing
@testable import NamusKitAI

// MARK: - Replies

struct ScriptedRepliesTests {
    /// Replies come in order, one for each request, and then the last one again.
    @Test func repliesComeInOrderAndTheLastRepeats() async throws {
        let session = ScriptedModel(replies: [.text("One"), .text("Two")]).makeSession()
        #expect(try await session.respond(to: "a") == "One")
        #expect(try await session.respond(to: "b") == "Two")
        #expect(try await session.respond(to: "c") == "Two")
    }

    /// With nothing scripted, every request fails.
    @Test func withNothingScriptedRequestsFail() async {
        let session = ScriptedModel().makeSession()
        await #expect(throws: AIError.generationFailed) {
            try await session.respond(to: "a")
        }
    }

    /// New replies take over from the next request.
    @Test func newRepliesTakeOverFromTheNextRequest() async throws {
        let model = ScriptedModel(replies: [.text("Old")])
        let session = model.makeSession()
        #expect(try await session.respond(to: "a") == "Old")
        await model.setReplies([.text("New"), .failure(.refusal)])
        #expect(try await session.respond(to: "b") == "New")
        await #expect(throws: AIError.refusal) {
            try await session.respond(to: "c")
        }
    }

    /// A responder replies to each request in its own way, here by the session's instructions.
    @Test func aResponderRepliesToEachRequest() async throws {
        let model = ScriptedModel { request in
            request.instructions == "Be polite." ? .text("Could you call me, please?") : .text("Call me.")
        }
        let polite = model.makeSession(instructions: "Be polite.")
        let brief = model.makeSession(instructions: "Be brief.")
        #expect(try await polite.respond(to: "x") == "Could you call me, please?")
        #expect(try await brief.respond(to: "x") == "Call me.")
    }

    /// A scripted failure fails the request with that error.
    @Test(arguments: [
        AIError.guardrailViolation, .refusal, .unsupportedLanguage, .contextSizeExceeded,
        .rateLimited(retryAfter: .seconds(30))
    ])
    func aScriptedFailureFailsTheRequest(_ error: AIError) async {
        let session = ScriptedModel(replies: [.failure(error)]).makeSession()
        await #expect(throws: error) {
            try await session.respond(to: "x")
        }
    }

    /// A scripted rate limit says how long to wait, as the real model's does.
    @Test func aScriptedRateLimitSaysHowLongToWait() async {
        let session = ScriptedModel(replies: [.failure(.rateLimited(retryAfter: .seconds(30)))]).makeSession()
        do {
            _ = try await session.respond(to: "x")
            Issue.record("The request succeeded.")
        } catch {
            #expect(error.retryAfter == .seconds(30))
        }
    }

    /// A text request gets structured content's string, or its JSON when it isn't a string.
    @Test func aTextRequestGetsContentAsText() async throws {
        let structure = GeneratedContent(properties: ["city": "Pune"])
        let session = ScriptedModel(replies: [.content(GeneratedContent("Plain")), .content(structure)]).makeSession()
        #expect(try await session.respond(to: "a") == "Plain")
        #expect(try await session.respond(to: "b") == structure.jsonString)
    }
}

// MARK: - What the model was asked

@Suite(.timeLimit(.minutes(1)))
struct ScriptedRequestsTests {
    /// Each prompt is recorded with its session's instructions and tools, its options, and which session sent it.
    @Test func eachPromptIsRecorded() async throws {
        let model = ScriptedModel(replies: [.text("ok")])
        let first = model.makeSession(instructions: "Summarise.", tools: [WeatherTool()])
        let second = model.makeSession()
        let greedy = ResponseOptions(sampling: .greedy, maximumTokens: 600)
        _ = try await first.respond(to: "Pick up the cake at five.", options: greedy)
        _ = try await second.respond(to: "Hello")
        _ = try await first.respond(to: "And the candles.")
        #expect(await model.requests == [
            ScriptedModel.Request(
                prompt: "Pick up the cake at five.",
                instructions: "Summarise.",
                options: greedy,
                toolNames: ["weather"],
                sessionIndex: 0
            ),
            ScriptedModel.Request(prompt: "Hello", sessionIndex: 1),
            ScriptedModel.Request(prompt: "And the candles.", instructions: "Summarise.", toolNames: ["weather"])
        ])
    }

    /// Asking a session to load ahead of a prompt is counted.
    @Test func prewarmingIsCounted() async {
        let model = ScriptedModel()
        let session = model.makeSession()
        await session.prewarm()
        await session.prewarm()
        #expect(await model.prewarmCount == 2)
    }

    /// Waiting for requests returns them once enough have arrived, and at once when they already have.
    @Test func waitingForRequestsReturnsThemOnceTheyArrive() async throws {
        let model = ScriptedModel(replies: [.text("ok")])
        let waiting = Task {
            await model.waitForRequests(count: 2)
        }
        let session = model.makeSession()
        _ = try await session.respond(to: "one")
        _ = try await session.respond(to: "two")
        #expect(await waiting.value.map(\.prompt) == ["one", "two"])
        #expect(await model.waitForRequests(count: 1).count == 2)
    }
}

// MARK: - Options

struct ScriptedOptionsTests {
    /// Options at the ends of their ranges are accepted, and recorded with the request.
    @Test(arguments: OptionSamples.inRange)
    func optionsInTheirRangesAreAccepted(_ options: ResponseOptions) async throws {
        let model = ScriptedModel(replies: [.text("ok")])
        #expect(try await model.makeSession().respond(to: "x", options: options) == "ok")
        #expect(await model.requests.map(\.options) == [options])
    }

    /// A request with an option outside its range fails as unsupported, whatever kind of request it is, before the
    /// model is asked, so it isn't recorded.
    @Test(arguments: OptionSamples.outOfRange + OptionSamples.notANumber)
    func optionsOutsideTheirRangesAreTurnedAway(_ options: ResponseOptions) async {
        let model = ScriptedModel(replies: [.text("Unused")])
        let session = model.makeSession()
        await #expect(throws: AIError.unsupportedRequest) {
            try await session.respond(to: "x", options: options)
        }
        await #expect(throws: AIError.unsupportedRequest) {
            try await session.respond(to: "x", generating: String.self, options: options)
        }
        await #expect(throws: AIError.unsupportedRequest) {
            try await session.streamResponse(to: "x", options: options).collect()
        }
        #expect(await model.requests.isEmpty)
    }
}

// MARK: - Availability

struct ScriptedAvailabilityTests {
    /// While the model is unavailable every kind of request fails saying why, and none is recorded; once it's
    /// available, it responds.
    @Test func anUnavailableModelSaysWhy() async throws {
        let model = ScriptedModel(availability: .unavailable(.notReady), replies: [.text("Ready now")])
        let session = model.makeSession()
        #expect(await model.availability == .unavailable(.notReady))
        await #expect(throws: AIError.unavailable(.notReady)) {
            try await session.respond(to: "x")
        }
        await #expect(throws: AIError.unavailable(.notReady)) {
            try await session.respond(to: "x", generating: String.self)
        }
        await #expect(throws: AIError.unavailable(.notReady)) {
            try await session.streamResponse(to: "x").collect()
        }
        #expect(await model.requests.isEmpty)

        await model.setAvailability(.available)
        #expect(await model.availability.isAvailable)
        #expect(try await session.respond(to: "x") == "Ready now")
    }
}

// MARK: - Structured content

struct ScriptedStructuredContentTests {
    /// Structured content decodes into the requested type.
    @Test func structuredContentDecodesIntoTheRequestedType() async throws {
        let content = GeneratedContent(properties: ["city": "Pune", "high": 31])
        let session = ScriptedModel(replies: [.content(content)]).makeSession()
        let forecast = try await session.respond(to: "Forecast for Pune?", generating: Forecast.self)
        #expect(forecast == Forecast(city: "Pune", high: 31))
    }

    /// Scripted text decodes as a string, and content that doesn't fit the type fails to decode.
    @Test func textDecodesAsAStringAndMismatchesFail() async throws {
        let session = ScriptedModel(replies: [.text("Pune"), .text("Not a forecast")]).makeSession()
        #expect(try await session.respond(to: "City?", generating: String.self) == "Pune")
        await #expect(throws: AIError.decodingFailed) {
            try await session.respond(to: "Forecast?", generating: Forecast.self)
        }
    }
}

// MARK: - Streams

@Suite(.timeLimit(.minutes(1)))
struct ScriptedStreamTests {
    /// A stream gives the response a word at a time, each snapshot the whole response so far, in order, ending with
    /// the whole response. A reader that falls behind skips some.
    @Test func aStreamGrowsAWordAtATime() async throws {
        let session = ScriptedModel(replies: [.text("See you at six.")]).makeSession()
        var snapshots: [String] = []
        for try await snapshot in session.streamResponse(to: "When?") {
            snapshots.append(snapshot)
        }
        let wordByWord = ["See", "See you", "See you at", "See you at six."]
        #expect(snapshots.last == "See you at six.")
        #expect(snapshots == wordByWord.filter(snapshots.contains))
    }

    /// Snapshots keep the response's spacing, and the last one is the whole response.
    @Test func snapshotsKeepTheSpacing() {
        #expect(ScriptedModel.snapshots(of: " Hi\nthere ") == [" Hi", " Hi\nthere", " Hi\nthere "])
        #expect(ScriptedModel.snapshots(of: "").isEmpty)
    }

    /// A stream fails with the scripted error.
    @Test func aStreamFailsWithTheScriptedError() async {
        let session = ScriptedModel(replies: [.failure(.guardrailViolation)]).makeSession()
        await #expect(throws: AIError.guardrailViolation) {
            try await session.streamResponse(to: "x").collect()
        }
    }

    /// Cancelling the task that reads a stream stops it with a cancellation.
    @Test func cancellingTheReaderStopsTheStream() async {
        let model = ScriptedModel(replies: [.pendingUntilCancelled])
        let session = model.makeSession()
        let reading = Task {
            try await session.streamResponse(to: "x").collect()
        }
        await model.waitForRequests(count: 1)
        reading.cancel()
        await #expect(throws: AIError.cancelled) {
            try await reading.value
        }
    }
}

// MARK: - Tools

struct ScriptedToolTests {
    /// A tool call runs the tool with its arguments decoded as the real model's are, records what it returned, and
    /// then the reply goes on.
    @Test func aToolCallRunsTheTool() async throws {
        let arguments = GeneratedContent(properties: ["city": "Pune"])
        let model = ScriptedModel(replies: [
            .callTool(named: "weather", arguments: arguments, then: .text("It's sunny in Pune today."))
        ])
        let session = model.makeSession(instructions: "Answer weather questions.", tools: [WeatherTool()])
        #expect(try await session.respond(to: "Weather in Pune?") == "It's sunny in Pune today.")
        #expect(await model.toolCalls == [
            ScriptedModel.ToolCall(name: "weather", arguments: arguments, output: "Sunny in Pune")
        ])
    }

    /// Tool calls chain, and a tool's structured output is recorded as JSON.
    @Test func toolCallsChainAndStructuredOutputIsJSON() async throws {
        let pune = GeneratedContent(properties: ["city": "Pune"])
        let model = ScriptedModel(replies: [
            .callTool(
                named: "weather",
                arguments: pune,
                then: .callTool(named: "forecast", arguments: pune, then: .text("Sunny, 31 degrees."))
            )
        ])
        let session = model.makeSession(instructions: nil, tools: [WeatherTool(), ForecastTool()])
        #expect(try await session.respond(to: "Pune?") == "Sunny, 31 degrees.")
        let calls = await model.toolCalls
        #expect(calls.map(\.name) == ["weather", "forecast"])
        #expect(calls.last?.output == Forecast(city: "Pune", high: 31).generatedContent.jsonString)
    }

    /// A tool that throws, or a name no tool has, fails the request naming the tool, and the call is recorded with
    /// no output.
    @Test func aFailingOrMissingToolFailsTheRequest() async {
        let sunday = GeneratedContent(properties: ["day": "Sunday"])
        let model = ScriptedModel(replies: [
            .callTool(named: "calendar", arguments: sunday, then: .text("Not reached")),
            .callTool(named: "contacts", arguments: sunday, then: .text("Not reached"))
        ])
        let session = model.makeSession(instructions: nil, tools: [CalendarTool()])
        await #expect(throws: AIError.toolFailed(name: "calendar")) {
            try await session.respond(to: "a")
        }
        await #expect(throws: AIError.toolFailed(name: "contacts")) {
            try await session.respond(to: "b")
        }
        #expect(await model.toolCalls == [
            ScriptedModel.ToolCall(name: "calendar", arguments: sunday, output: nil),
            ScriptedModel.ToolCall(name: "contacts", arguments: sunday, output: nil)
        ])
    }
}

extension ScriptedToolTests {
    /// A request cancelled while a tool runs stops once the tool returns, and the call is recorded.
    @Test func aRequestCancelledDuringAToolCallStopsAfterIt() async {
        let note = GeneratedContent(properties: ["note": "x"])
        let model = ScriptedModel(replies: [
            .callTool(named: "interrupt", arguments: note, then: .text("Not reached"))
        ])
        let session = model.makeSession(instructions: nil, tools: [CancellingTool()])
        let request = Task {
            try await session.respond(to: "x")
        }
        await #expect(throws: AIError.cancelled) {
            try await request.value
        }
        #expect(await model.toolCalls == [ScriptedModel.ToolCall(name: "interrupt", arguments: note, output: "done")])
    }
}

// MARK: - One prompt at a time, and cancellation

@Suite(.timeLimit(.minutes(1)))
struct ScriptedConcurrencyTests {
    /// A session takes one prompt at a time: a second prompt while it's responding fails as busy and isn't recorded,
    /// other sessions carry on, and once the first prompt is done the session responds again.
    @Test func aSessionTakesOnePromptAtATime() async throws {
        let model = ScriptedModel(replies: [.pendingUntilCancelled, .text("Other session"), .text("Again")])
        let session = model.makeSession()
        let first = Task {
            try await session.respond(to: "first")
        }
        await model.waitForRequests(count: 1)

        await #expect(throws: AIError.busy) {
            try await session.respond(to: "second")
        }
        #expect(try await model.makeSession().respond(to: "elsewhere") == "Other session")

        first.cancel()
        await #expect(throws: AIError.cancelled) {
            try await first.value
        }
        #expect(try await session.respond(to: "third") == "Again")
        #expect(await model.requests.map(\.prompt) == ["first", "elsewhere", "third"])
    }

    /// A request whose task is already cancelled fails at once and isn't recorded.
    @Test func anAlreadyCancelledRequestIsTurnedAway() async {
        let model = ScriptedModel(replies: [.text("Unused")])
        let session = model.makeSession()
        let request = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await session.respond(to: "x")
        }
        await #expect(throws: AIError.cancelled) {
            try await request.value
        }
        #expect(await model.requests.isEmpty)
    }
}
