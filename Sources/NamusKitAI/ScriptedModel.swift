import Foundation
import FoundationModels

/// A stand-in for a generative model in tests: it gives scripted replies and records what it was asked.
///
/// It never needs the real model, so tests run on any Mac or simulator.
///
/// ```swift
/// @Test func aNoteIsSummarisedInOneSentence() async throws {
///     let model = ScriptedModel(replies: [.text("Buy milk and eggs.")])
///     let summary = try await NoteSummary(model: model).summary(of: note)
///     #expect(summary == "Buy milk and eggs.")
///     #expect(await model.requests.map(\.prompt) == [note])
/// }
/// ```
///
/// It behaves like a real model where tests need it to: it fails with ``AIError/unavailable(_:)`` while its
/// availability says so, a session that is still responding fails a second prompt with ``AIError/busy``, options
/// outside their ranges fail with ``AIError/unsupportedRequest``, and a cancelled task fails with
/// ``AIError/cancelled``.
public actor ScriptedModel: GenerativeModel {
    /// What the model does with a request.
    public indirect enum Reply: Sendable, Equatable {
        /// Responds with the text. A stream gives it a word at a time, and a structured request decodes it as a
        /// string.
        case text(String)
        /// Responds with structured content, which a structured request decodes into its type. A text request gets
        /// the content's string, or its JSON when it isn't a string.
        case content(GeneratedContent)
        /// Fails with the error.
        case failure(AIError)
        /// Calls the session's tool with the given name and arguments, then does what `then` says.
        ///
        /// The tool's arguments are decoded from `arguments` just as the real model's are, so the tool's own code
        /// runs. A tool that throws, or a name no tool has, fails the request with ``AIError/toolFailed(name:)``.
        case callTool(named: String, arguments: GeneratedContent, then: Reply)
        /// Never responds: the request waits until its task is cancelled, then fails with ``AIError/cancelled``.
        case pendingUntilCancelled
    }

    /// A prompt the model accepted.
    public struct Request: Sendable, Hashable {
        /// The prompt.
        public var prompt: String
        /// The instructions of the session that sent it.
        public var instructions: String?
        /// The options it was sent with.
        public var options: ResponseOptions
        /// The names of the session's tools, in order.
        public var toolNames: [String]
        /// Which session sent it: 0 for the first session to send a prompt, 1 for the next, and so on.
        public var sessionIndex: Int

        /// A request, as a test expects it.
        ///
        /// - Parameters:
        ///   - prompt: The prompt.
        ///   - instructions: The instructions of the session that sent it.
        ///   - options: The options it was sent with.
        ///   - toolNames: The names of the session's tools, in order.
        ///   - sessionIndex: Which session sent it, counting from 0.
        public init(
            prompt: String,
            instructions: String? = nil,
            options: ResponseOptions = ResponseOptions(),
            toolNames: [String] = [],
            sessionIndex: Int = 0
        ) {
            self.prompt = prompt
            self.instructions = instructions
            self.options = options
            self.toolNames = toolNames
            self.sessionIndex = sessionIndex
        }
    }

    /// A tool call the model made.
    public struct ToolCall: Sendable, Equatable {
        /// The name of the tool.
        public var name: String
        /// The arguments the tool was called with.
        public var arguments: GeneratedContent
        /// What the tool returned, as text: nil when it threw, or when the session had no tool with the name.
        public var output: String?

        /// A tool call, as a test expects it.
        ///
        /// - Parameters:
        ///   - name: The name of the tool.
        ///   - arguments: The arguments the tool was called with.
        ///   - output: What the tool returned, as text, or nil when the call failed.
        public init(name: String, arguments: GeneratedContent, output: String?) {
            self.name = name
            self.arguments = arguments
            self.output = output
        }
    }

    /// The prompts the model accepted, in order. A prompt it turned away, because the model was unavailable, the
    /// session was busy, an option was out of its range or the task was already cancelled, isn't here.
    public private(set) var requests: [Request] = []
    /// The tool calls the model made, in order.
    public private(set) var toolCalls: [ToolCall] = []
    /// How many times a session asked the model to load ahead of a prompt.
    public private(set) var prewarmCount = 0
    /// Whether the model can respond. Change it with ``setAvailability(_:)``.
    public private(set) var availability: ModelAvailability

    private var script: Script
    private var repliesGiven = 0
    private var respondingSessions: Set<UUID> = []
    private var sessionIndices: [UUID: Int] = [:]
    private var requestWaiters: [AsyncStream<Void>.Continuation] = []

    /// A model that gives `replies` in order, one for each request, and then the last one again.
    ///
    /// - Parameters:
    ///   - availability: Whether the model can respond.
    ///   - replies: What the model does with each request. With none, every request fails with
    ///     ``AIError/generationFailed``.
    public init(availability: ModelAvailability = .available, replies: [Reply] = []) {
        self.availability = availability
        script = .replies(replies)
    }

    /// A model that asks `reply` what to do with each request, such as replying to each set of instructions in its
    /// own way.
    ///
    /// - Parameters:
    ///   - availability: Whether the model can respond.
    ///   - reply: What the model does with a request.
    public init(availability: ModelAvailability = .available, reply: @escaping @Sendable (Request) -> Reply) {
        self.availability = availability
        script = .responder(reply)
    }

    /// Changes whether the model can respond, as when the real model finishes downloading.
    ///
    /// - Parameter availability: Whether the model can respond from now on.
    public func setAvailability(_ availability: ModelAvailability) {
        self.availability = availability
    }

    /// Gives `replies` to the next requests in order, and then the last one again.
    ///
    /// - Parameter replies: What the model does with each of the next requests.
    public func setReplies(_ replies: [Reply]) {
        script = .replies(replies)
        repliesGiven = 0
    }

    /// Waits until the model has accepted at least `count` requests, such as to be sure a request is under way
    /// before a test cancels it. It returns early if the waiting task is cancelled.
    ///
    /// - Parameter count: How many requests to wait for.
    /// - Returns: Every request accepted so far.
    @discardableResult
    public func waitForRequests(count: Int) async -> [Request] {
        while requests.count < count, !Task.isCancelled {
            let (arrivals, continuation) = AsyncStream<Void>.makeStream()
            requestWaiters.append(continuation)
            for await _ in arrivals {
                break
            }
        }
        return requests
    }

    /// Opens a session whose requests this model answers and records.
    ///
    /// - Parameters:
    ///   - instructions: The session's instructions, recorded with each request.
    ///   - tools: Tools that ``Reply/callTool(named:arguments:then:)`` replies call.
    /// - Returns: The new session.
    public nonisolated func makeSession(instructions: String?, tools: [any Tool]) -> any ModelSession {
        ScriptedSession(model: self, instructions: instructions, tools: tools)
    }
}

extension ScriptedModel {
    /// Where the replies come from.
    private enum Script {
        case replies([Reply])
        case responder(@Sendable (Request) -> Reply)
    }

    /// Accepts a prompt from `session` and works out the response, or why there's none.
    func reply(to prompt: String, options: ResponseOptions, from session: ScriptedSession) async throws(AIError)
        -> GeneratedContent {
        if Task.isCancelled {
            throw .cancelled
        }
        try options.validate()
        if case .unavailable(let reason) = availability {
            throw .unavailable(reason)
        }
        guard respondingSessions.insert(session.id).inserted else {
            throw .busy
        }
        defer {
            respondingSessions.remove(session.id)
        }
        let request = Request(
            prompt: prompt,
            instructions: session.instructions,
            options: options,
            toolNames: session.tools.map { $0.name },
            sessionIndex: sessionIndex(of: session.id)
        )
        requests.append(request)
        notifyRequestWaiters()
        return try await perform(nextReply(for: request), tools: session.tools)
    }

    /// Counts a session's request to load the model ahead of a prompt.
    func recordPrewarm() {
        prewarmCount += 1
    }

    private func nextReply(for request: Request) -> Reply {
        switch script {
        case .replies(let replies):
            guard let last = replies.last else {
                return .failure(.generationFailed)
            }
            defer {
                repliesGiven += 1
            }
            return repliesGiven < replies.count ? replies[repliesGiven] : last
        case .responder(let responder):
            return responder(request)
        }
    }

    private func perform(_ reply: Reply, tools: [any Tool]) async throws(AIError) -> GeneratedContent {
        switch reply {
        case .text(let text):
            return GeneratedContent(text)
        case .content(let content):
            return content
        case .failure(let error):
            throw error
        case .callTool(let name, let arguments, let then):
            try await callTool(named: name, arguments: arguments, tools: tools)
            if Task.isCancelled {
                throw .cancelled
            }
            return try await perform(then, tools: tools)
        case .pendingUntilCancelled:
            await Self.waitUntilCancelled()
            throw .cancelled
        }
    }

    private func callTool(named name: String, arguments: GeneratedContent, tools: [any Tool]) async throws(AIError) {
        guard let tool = tools.first(where: { $0.name == name }) else {
            toolCalls.append(ToolCall(name: name, arguments: arguments, output: nil))
            throw .toolFailed(name: name)
        }
        do {
            let output = try await Self.output(of: tool, arguments: arguments)
            toolCalls.append(ToolCall(name: name, arguments: arguments, output: output))
        } catch {
            toolCalls.append(ToolCall(name: name, arguments: arguments, output: nil))
            throw error is CancellationError ? AIError.cancelled : AIError.toolFailed(name: name)
        }
    }

    private func sessionIndex(of session: UUID) -> Int {
        if let index = sessionIndices[session] {
            return index
        }
        let index = sessionIndices.count
        sessionIndices[session] = index
        return index
    }

    private func notifyRequestWaiters() {
        for waiter in requestWaiters {
            waiter.yield()
            waiter.finish()
        }
        requestWaiters.removeAll()
    }

    /// Calls `tool` the way the real model does: its arguments decoded from `arguments`, its output read as text.
    @concurrent
    private static func output<T: Tool>(of tool: T, arguments: GeneratedContent) async throws -> String {
        let decoded = try T.Arguments(arguments)
        return outputText(try await tool.call(arguments: decoded))
    }

    /// Returns once the calling task is cancelled.
    private static func waitUntilCancelled() async {
        let (never, continuation) = AsyncStream<Never>.makeStream()
        for await _ in never {}
        withExtendedLifetime(continuation) {}
    }

    /// A tool's output as text: a string as it is, structured content as JSON.
    private static func outputText(_ output: some PromptRepresentable) -> String {
        switch output {
        case let string as String:
            string
        case let convertible as any ConvertibleToGeneratedContent:
            responseText(from: convertible.generatedContent)
        default:
            String(describing: output)
        }
    }

    /// The text a text request gets for `content`: its string, or its JSON when it isn't a string.
    static func responseText(from content: GeneratedContent) -> String {
        if case .string(let string) = content.kind {
            return string
        }
        return content.jsonString
    }

    /// The snapshots a stream gives for `text`: one more word each time, the last the whole text.
    static func snapshots(of text: String) -> [String] {
        var snapshots: [String] = []
        var end = text.startIndex
        while end < text.endIndex {
            end = text[end...].firstIndex { !$0.isWhitespace } ?? text.endIndex
            end = text[end...].firstIndex(where: \.isWhitespace) ?? text.endIndex
            snapshots.append(String(text[..<end]))
        }
        return snapshots
    }
}

/// A session on a ``ScriptedModel``, which answers its requests and keeps track of whether it's busy.
struct ScriptedSession: ModelSession {
    let model: ScriptedModel
    let id = UUID()
    let instructions: String?
    let tools: [any Tool]

    func respond(to prompt: String, options: ResponseOptions) async throws(AIError) -> String {
        ScriptedModel.responseText(from: try await model.reply(to: prompt, options: options, from: self))
    }

    func respond<Content: Generable & Sendable>(
        to prompt: String,
        generating type: Content.Type,
        options: ResponseOptions
    ) async throws(AIError) -> Content {
        let content = try await model.reply(to: prompt, options: options, from: self)
        do {
            return try Content(content)
        } catch {
            throw .decodingFailed
        }
    }

    func streamResponse(to prompt: String, options: ResponseOptions) -> TextStream {
        let (stream, continuation) = AsyncThrowingStream<String, any Error>.makeStream()
        let writing = Task {
            do {
                let content = try await model.reply(to: prompt, options: options, from: self)
                for snapshot in ScriptedModel.snapshots(of: ScriptedModel.responseText(from: content)) {
                    continuation.yield(snapshot)
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in writing.cancel() }
        return TextStream(stream)
    }

    func prewarm() async {
        await model.recordPrewarm()
    }
}
