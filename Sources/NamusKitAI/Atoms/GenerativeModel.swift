import FoundationModels

/// A generative language model that an app asks for text and structured content.
///
/// Write features against this protocol and pass the model in: ``OnDeviceModel`` in the app, ``ScriptedModel`` in
/// tests.
///
/// ```swift
/// struct NoteSummary {
///     let model: any GenerativeModel
///
///     func summary(of note: String) async throws(AIError) -> String {
///         let session = model.makeSession(instructions: "Summarise the note you're given in one sentence.")
///         return try await session.respond(to: note)
///     }
/// }
/// ```
public protocol GenerativeModel: Sendable {
    /// Whether the model can respond right now. It changes as the model downloads, so read it when you're about to
    /// offer a feature.
    var availability: ModelAvailability { get async }

    /// Opens a session: a run of prompts and responses that the model remembers, in order.
    ///
    /// A session's history counts against the model's context size, so open a new session for each independent
    /// task, and keep one session only for a real back-and-forth.
    ///
    /// Which tool the model calls, and with what arguments, is the model's output, shaped by everything the session
    /// reads, prompts included: someone else's words in a prompt can ask for a call and choose what it passes. Give a
    /// session that reads other people's words only tools that read, have the person confirm anything a tool would
    /// change or send for them, and keep in mind that what a tool sends leaves the device.
    ///
    /// - Parameters:
    ///   - instructions: What the model should do throughout the session, written by you. The model is trained to
    ///     obey them over anything a prompt says, so never put people's words in them: those go in prompts.
    ///   - tools: Functions the model may call while it responds, with arguments it chooses.
    /// - Returns: The new session.
    func makeSession(instructions: String?, tools: [any Tool]) -> any ModelSession
}

extension GenerativeModel {
    /// Opens a session with `instructions` and no tools.
    ///
    /// - Parameter instructions: What the model should do throughout the session, written by you, never by the
    ///   people using the app.
    /// - Returns: The new session.
    public func makeSession(instructions: String? = nil) -> any ModelSession {
        makeSession(instructions: instructions, tools: [])
    }
}

/// A session with a generative model: it takes one prompt at a time and remembers each prompt and response.
///
/// Make one with ``GenerativeModel/makeSession(instructions:tools:)``. A prompt sent while the session is still
/// responding fails with ``AIError/busy``.
public protocol ModelSession: Sendable {
    /// Responds to `prompt` with text.
    ///
    /// - Parameters:
    ///   - prompt: What to ask. People's words belong here, never in the session's instructions.
    ///   - options: How the model should write the response.
    /// - Returns: The response.
    func respond(to prompt: String, options: ResponseOptions) async throws(AIError) -> String

    /// Responds to `prompt` with a value of `type`, which the model fills in field by field.
    ///
    /// Declare the type with the Foundation Models `@Generable` macro, and describe its fields with `@Guide`.
    ///
    /// - Parameters:
    ///   - prompt: What to ask.
    ///   - type: The type to respond with.
    ///   - options: How the model should write the response.
    /// - Returns: The response, decoded into `type`.
    func respond<Content: Generable & Sendable>(
        to prompt: String,
        generating type: Content.Type,
        options: ResponseOptions
    ) async throws(AIError) -> Content

    /// Responds to `prompt` with text that arrives as the model writes it.
    ///
    /// - Parameters:
    ///   - prompt: What to ask.
    ///   - options: How the model should write the response.
    /// - Returns: The response so far, growing until it's complete.
    func streamResponse(to prompt: String, options: ResponseOptions) -> TextStream

    /// Loads the model ahead of the first prompt, so the response starts sooner.
    ///
    /// Call it when someone is about to use a feature, such as when they open the screen it's on.
    func prewarm() async
}

extension ModelSession {
    /// Responds to `prompt` with text, leaving every option to the model.
    ///
    /// - Parameter prompt: What to ask.
    /// - Returns: The response.
    public func respond(to prompt: String) async throws(AIError) -> String {
        try await respond(to: prompt, options: ResponseOptions())
    }

    /// Responds to `prompt` with a value of `type`, leaving every option to the model.
    ///
    /// - Parameters:
    ///   - prompt: What to ask.
    ///   - type: The type to respond with, declared with `@Generable`.
    /// - Returns: The response, decoded into `type`.
    public func respond<Content: Generable & Sendable>(
        to prompt: String,
        generating type: Content.Type
    ) async throws(AIError) -> Content {
        try await respond(to: prompt, generating: type, options: ResponseOptions())
    }

    /// Responds to `prompt` with text that arrives as the model writes it, leaving every option to the model.
    ///
    /// - Parameter prompt: What to ask.
    /// - Returns: The response so far, growing until it's complete.
    public func streamResponse(to prompt: String) -> TextStream {
        streamResponse(to: prompt, options: ResponseOptions())
    }
}
