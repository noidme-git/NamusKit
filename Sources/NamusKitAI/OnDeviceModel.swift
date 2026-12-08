import Foundation
import FoundationModels
import NamusKitCore

/// The generative model built into the operating system, through Apple's Foundation Models framework.
///
/// The model runs on the device, so prompts and responses never leave it. It's there on devices that support Apple
/// Intelligence, once the person has turned Apple Intelligence on and the model has downloaded, so check
/// ``availability`` before you offer a feature.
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
    private let logSink: (any LogSink)?

    /// The system's model, tuned for `useCase` and checked by `guardrails`.
    ///
    /// - Parameters:
    ///   - useCase: What the model is tuned for.
    ///   - guardrails: How the system checks prompts and responses.
    ///   - logSink: Where to record why responses fail, as warnings in the "ai" category. An entry names the
    ///     framework's error by its type and case, or its domain and code: never a prompt, a response or a tool's
    ///     arguments.
    public init(useCase: UseCase = .general, guardrails: Guardrails = .standard, logSink: (any LogSink)? = nil) {
        model = SystemLanguageModel(useCase: useCase.frameworkUseCase, guardrails: guardrails.frameworkGuardrails)
        self.logSink = logSink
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
    ///   - tools: Functions the model may call while it responds.
    /// - Returns: The new session.
    public func makeSession(instructions: String?, tools: [any Tool]) -> any ModelSession {
        OnDeviceSession(model: model, instructions: instructions, tools: tools, logSink: logSink)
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

/// A session on the system's model: a Foundation Models session, with the kit's options, errors and stream.
struct OnDeviceSession: ModelSession {
    private let model: SystemLanguageModel
    private let session: LanguageModelSession
    private let logSink: (any LogSink)?

    init(model: SystemLanguageModel, instructions: String?, tools: [any Tool], logSink: (any LogSink)?) {
        self.model = model
        session = LanguageModelSession(model: model, tools: tools, instructions: instructions)
        self.logSink = logSink
    }

    func respond(to prompt: String, options: ResponseOptions) async throws(AIError) -> String {
        try checkCanRespond(with: options)
        do {
            return try await session.respond(to: prompt, options: GenerationOptions(options)).content
        } catch {
            throw failure(error)
        }
    }

    func respond<Content: Generable & Sendable>(
        to prompt: String,
        generating type: Content.Type,
        options: ResponseOptions
    ) async throws(AIError) -> Content {
        try checkCanRespond(with: options)
        do {
            return try await session.respond(
                to: prompt,
                generating: type,
                includeSchemaInPrompt: true,
                options: GenerationOptions(options)
            ).content
        } catch {
            throw failure(error)
        }
    }

    func streamResponse(to prompt: String, options: ResponseOptions) -> TextStream {
        TextStream { yield in
            try checkCanRespond(with: options)
            do {
                for try await snapshot in session.streamResponse(to: prompt, options: GenerationOptions(options)) {
                    yield(snapshot.content)
                }
            } catch {
                throw failure(error)
            }
        }
    }

    func prewarm() async {
        session.prewarm()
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

    /// `error` in the kit's terms, recorded in the log when the framework threw it.
    private func failure(_ error: any Error) -> AIError {
        Self.failure(
            from: error,
            availability: { ModelAvailability(model.availability) },
            logSink: logSink,
            now: { Date() }
        )
    }

    /// `error` in the kit's terms. A failure the framework threw is recorded in `logSink` by what identifies it,
    /// never by its text; a cancellation, or an error the kit threw itself, isn't.
    ///
    /// - Parameters:
    ///   - error: What a response failed with.
    ///   - availability: The model's availability, read only when the framework says the model's assets are missing.
    ///   - logSink: Where to record the failure, if anywhere.
    ///   - now: The time, to date the entry and to say how long a rate limit lasts.
    /// - Returns: The kit's error.
    static func failure(
        from error: any Error,
        availability: () -> ModelAvailability,
        logSink: (any LogSink)?,
        now: () -> Date
    ) -> AIError {
        let failure = AIError(foundationModelsError: error, availability: availability, now: now)
        if let logSink, !(error is AIError), failure != .cancelled {
            logSink.record(LogEntry(
                level: .warning,
                category: "ai",
                message: "A response failed with \(failure), from \(ErrorSummary.text(for: error))",
                date: now()
            ))
        }
        return failure
    }
}
