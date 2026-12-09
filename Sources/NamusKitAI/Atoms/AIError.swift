import NamusKitCore

/// What went wrong while working with a generative model or a prompt template.
///
/// Every error this kit throws is an `AIError`, so a `catch` can switch over the cases. The cases carry no prompt or
/// response text, so an app can log them without leaking what people wrote.
public enum AIError: Error, Sendable, Hashable {
    /// The model can't respond on this device right now; the reason says whether that can change.
    case unavailable(ModelAvailability.Reason)
    /// The system's safety guardrails flagged the prompt or the response.
    case guardrailViolation
    /// The model declined to respond.
    case refusal
    /// The prompt is in a language or locale the model doesn't support.
    case unsupportedLanguage
    /// The session's instructions, prompts, tool output and responses together have more tokens than the model's
    /// context size. Start a new session with less in it.
    case contextSizeExceeded
    /// The system is limiting how often the app may use the model, for example while the app is in the background.
    ///
    /// `retryAfter` is how long until the limit resets, when the system says, and nil when it doesn't.
    case rateLimited(retryAfter: Duration?)
    /// The session is still responding to an earlier prompt. A session takes one prompt at a time.
    case busy
    /// The model didn't finish in time.
    case timedOut
    /// The response couldn't be decoded into the requested type.
    case decodingFailed
    /// The request asked for something the model can't do, such as a generation guide it doesn't support, or a
    /// ``ResponseOptions`` value outside its range.
    case unsupportedRequest
    /// A tool the model called threw an error.
    ///
    /// To let the model work around a problem instead, return a description of it from the tool rather than throw.
    case toolFailed(name: String)
    /// A prompt template isn't valid: a placeholder isn't closed, a placeholder's name isn't a valid name, or the
    /// value length limit isn't positive.
    case invalidTemplate
    /// A prompt template has a placeholder that no value was given for.
    case missingValue(placeholder: String)
    /// A value was given for a placeholder the prompt template doesn't have.
    case unexpectedValue(placeholder: String)
    /// The task was cancelled before the model finished.
    case cancelled
    /// The model failed for a reason this kit doesn't recognise.
    case generationFailed

    /// Whether the same request might succeed if it's made again later.
    ///
    /// True when the model was busy, rate-limited, slow, not ready yet, or failed for an unknown reason. False when
    /// the request itself is the problem, or the person has to change something first.
    public var isRetryable: Bool {
        switch self {
        case .unavailable(let reason):
            reason == .notReady
        case .rateLimited, .busy, .timedOut, .decodingFailed, .generationFailed:
            true
        case .guardrailViolation, .refusal, .unsupportedLanguage, .contextSizeExceeded, .unsupportedRequest,
             .toolFailed, .invalidTemplate, .missingValue, .unexpectedValue, .cancelled:
            false
        }
    }

    /// How long to wait before making the request again, when the system said: the wait of
    /// ``rateLimited(retryAfter:)``, and nil for every other error.
    public var retryAfter: Duration? {
        guard case .rateLimited(let retryAfter) = self else {
            return nil
        }
        return retryAfter
    }
}

extension AIError: LoggableError {
    /// The case, and the details that are safe to log: why the model is unavailable, and how long a rate limit lasts.
    /// Never a tool's or a placeholder's name, which the app chose.
    public var logDescription: String {
        switch self {
        case .unavailable(let reason):
            "AIError.unavailable \(reason)"
        case .rateLimited(let retryAfter):
            retryAfter.map { "AIError.rateLimited \($0)" } ?? "AIError.rateLimited"
        case .guardrailViolation: "AIError.guardrailViolation"
        case .refusal: "AIError.refusal"
        case .unsupportedLanguage: "AIError.unsupportedLanguage"
        case .contextSizeExceeded: "AIError.contextSizeExceeded"
        case .busy: "AIError.busy"
        case .timedOut: "AIError.timedOut"
        case .decodingFailed: "AIError.decodingFailed"
        case .unsupportedRequest: "AIError.unsupportedRequest"
        case .toolFailed: "AIError.toolFailed"
        case .invalidTemplate: "AIError.invalidTemplate"
        case .missingValue: "AIError.missingValue"
        case .unexpectedValue: "AIError.unexpectedValue"
        case .cancelled: "AIError.cancelled"
        case .generationFailed: "AIError.generationFailed"
        }
    }
}

extension AIError {
    /// `error` as an `AIError`: itself when it is one, ``cancelled`` for a cancellation, and ``generationFailed`` for
    /// anything else.
    init(converting error: any Error) {
        switch error {
        case let error as AIError:
            self = error
        case is CancellationError:
            self = .cancelled
        default:
            self = .generationFailed
        }
    }
}
