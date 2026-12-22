import Foundation
import FoundationModels
import NamusKitCore

/// The generative model built into the operating system, through Apple's Foundation Models framework.
///
/// The model runs on the device, so prompts and responses never leave it, except what the app's own tools send: a
/// tool's arguments are the model's output. It's there on devices that support Apple Intelligence, once the person
/// has turned Apple Intelligence on and the model has downloaded, so check ``availability`` before you offer a
/// feature.
///
/// ```swift
/// let model = OnDeviceModel()
/// guard model.availability.isAvailable else { return }
/// let session = model.makeSession(instructions: "Suggest a short, friendly title for the note you're given.")
/// let title = try await session.respond(to: note)
/// ```
public struct OnDeviceModel: GenerativeModel {
    /// What the model is tuned for.
    public enum UseCase: Sendable, Hashable {
        /// Text in general: answering, writing, rewriting and summarising.
        case general
        /// Tagging and extraction: finding topics, entities and labels in text.
        case contentTagging
    }

    /// How the system's safety guardrails check prompts and responses.
    public enum Guardrails: Sendable, Hashable {
        /// The standard checks: unsafe content in a prompt or a response fails with ``AIError/guardrailViolation``.
        case standard
        /// Looser checks for transforming text people supply, such as summarising or rewriting a message on a
        /// sensitive subject. They apply to text responses; structured responses keep the standard checks.
        case permissiveContentTransformations
    }

    private let model: SystemLanguageModel
    /// The log the model was given, writing under the "ai" category.
    let log: Log

    /// The system's model, tuned for `useCase` and checked by `guardrails`.
    ///
    /// - Parameters:
    ///   - useCase: What the model is tuned for.
    ///   - guardrails: How the system checks prompts and responses.
    ///   - log: Where to write the sessions opened, the responses asked for and how each ended, under the "ai"
    ///     category. An entry names an error by its type and case, or its domain and code: never instructions, a
    ///     prompt, a response, or a tool's name or arguments. By default, nothing is written.
    public init(useCase: UseCase = .general, guardrails: Guardrails = .standard, log: Log = .disabled) {
        model = SystemLanguageModel(useCase: useCase.frameworkUseCase, guardrails: guardrails.frameworkGuardrails)
        var log = log
        log.category = "ai"
        self.log = log
    }

    /// Whether the model can respond right now. It changes as the model downloads, so read it when you're about to
    /// offer a feature.
    public var availability: ModelAvailability {
        ModelAvailability(model.availability)
    }

    /// The most tokens a session holds: its instructions, prompts, tool output and responses together.
    public var contextSize: Int {
        model.contextSize
    }

    /// Whether the model can read and write the language of `locale`.
    ///
    /// - Parameter locale: The locale whose language to check, such as that of a message you'd ask the model about.
    ///   By default, the person's current locale.
    /// - Returns: True when the model supports that language.
    public func supportsLanguage(of locale: Locale = .current) -> Bool {
        model.supportsLocale(locale)
    }

    /// Opens a session on the system's model.
    ///
    /// - Parameters:
    ///   - instructions: What the model should do throughout the session, written by you, never by the people using
    ///     the app.
    ///   - tools: Functions the model may call while it responds, with arguments it chooses: see
    ///     ``GenerativeModel/makeSession(instructions:tools:)`` for which tools a session that reads other people's
    ///     words should have.
    /// - Returns: The new session.
    public func makeSession(instructions: String?, tools: [any Tool]) -> any ModelSession {
        log.info("Opened a session with \(tools.count) tool(s), with instructions: \(instructions != nil)")
        return OnDeviceSession(model: model, instructions: instructions, tools: tools, log: log)
    }
}

extension OnDeviceModel.UseCase {
    /// The framework's use case for this one.
    var frameworkUseCase: SystemLanguageModel.UseCase {
        switch self {
        case .general:
            .general
        case .contentTagging:
            .contentTagging
        }
    }
}

extension OnDeviceModel.Guardrails {
    /// The framework's guardrails for these.
    var frameworkGuardrails: SystemLanguageModel.Guardrails {
        switch frameworkName {
        case .default:
            .default
        case .permissiveContentTransformations:
            .permissiveContentTransformations
        }
    }

    /// The framework's name for these guardrails. Its values can't be compared, so tests check the name instead.
    var frameworkName: FrameworkGuardrailsName {
        switch self {
        case .standard:
            .default
        case .permissiveContentTransformations:
            .permissiveContentTransformations
        }
    }
}

/// The framework's guardrails, by the names it gives them.
enum FrameworkGuardrailsName: Equatable {
    case `default`
    case permissiveContentTransformations
}

/// What a session is asked to respond with, as its log names it.
enum ResponseKind: String, Sendable, CustomStringConvertible {
    /// Text, all at once.
    case text
    /// A value of a `@Generable` type.
    case structured
    /// Text that arrives as the model writes it.
    case streamed

    var description: String {
        rawValue
    }
}

/// A session on the system's model: a Foundation Models session, with the kit's options, errors and stream.
///
/// Every response goes through ``responding(_:options:_:)``, which logs that it was asked for and how it ended.
struct OnDeviceSession: ModelSession {
    private let model: SystemLanguageModel
    private let session: LanguageModelSession
    private let log: Log

    init(model: SystemLanguageModel, instructions: String?, tools: [any Tool], log: Log) {
        self.model = model
        session = LanguageModelSession(model: model, tools: tools, instructions: instructions)
        self.log = log
    }

    func respond(to prompt: String, options: ResponseOptions) async throws(AIError) -> String {
        try await responding(.text, options: options) {
            try await session.respond(to: prompt, options: GenerationOptions(options)).content
        }
    }

    func respond<Content: Generable & Sendable>(
        to prompt: String,
        generating type: Content.Type,
        options: ResponseOptions
    ) async throws(AIError) -> Content {
        try await responding(.structured, options: options) {
            try await session.respond(
                to: prompt,
                generating: type,
                includeSchemaInPrompt: true,
                options: GenerationOptions(options)
            ).content
        }
    }

    func streamResponse(to prompt: String, options: ResponseOptions) -> TextStream {
        TextStream { yield in
            try await responding(.streamed, options: options) {
                for try await snapshot in session.streamResponse(to: prompt, options: GenerationOptions(options)) {
                    yield(snapshot.content)
                }
            }
        }
    }

    func prewarm() async {
        log.info("Loading the model ahead of a prompt")
        session.prewarm()
    }

    /// Asks the framework for a response of `kind` once the session can respond with `options`, logging the request
    /// and how it ended.
    private func responding<Response>(
        _ kind: ResponseKind,
        options: ResponseOptions,
        _ response: () async throws -> Response
    ) async throws(AIError) -> Response {
        log.info("Asked for a \(public: kind) response")
        do {
            try checkCanRespond(with: options)
            let value = try await response()
            log.debug("Gave a \(public: kind) response")
            return value
        } catch {
            throw Self.failure(
                from: error,
                of: kind,
                availability: { ModelAvailability(model.availability) },
                log: log,
                now: { Date() }
            )
        }
    }

    /// Throws before the framework is asked when the task is cancelled, an option is out of its range, or the model
    /// can't respond.
    private func checkCanRespond(with options: ResponseOptions) throws(AIError) {
        if Task.isCancelled {
            throw .cancelled
        }
        try options.validate()
        if case .unavailable(let reason) = ModelAvailability(model.availability) {
            throw .unavailable(reason)
        }
    }

    /// `error` in the kit's terms, written to `log`: a cancellation as a debug line, options out of range as a
    /// warning, and every other failure as an error, naming the error by what identifies it and never by its text.
    ///
    /// - Parameters:
    ///   - error: What a response failed with: an ``AIError`` the session threw before asking the framework, or what
    ///     the framework threw.
    ///   - kind: What the response was to be.
    ///   - availability: The model's availability, read only when the framework says the model's assets are missing.
    ///   - log: Where to write the failure. The log dates the entry by its own clock.
    ///   - now: The time, read only to say how long a rate limit lasts.
    /// - Returns: The kit's error.
    static func failure(
        from error: any Error,
        of kind: ResponseKind,
        availability: () -> ModelAvailability,
        log: Log,
        now: () -> Date
    ) -> AIError {
        let failure = AIError(foundationModelsError: error, availability: availability, now: now)
        let isTheKits = error is AIError
        switch failure {
        case .cancelled:
            log.debug("The \(public: kind) response was cancelled")
        case .unsupportedRequest where isTheKits:
            log.warning("Turned away a \(public: kind) response: an option is out of its range")
        default:
            if isTheKits {
                log.error("Couldn't give a \(public: kind) response: \(failure)")
            } else {
                log.error("A \(public: kind) response failed with \(failure), from \(error)")
            }
        }
        return failure
    }
}
