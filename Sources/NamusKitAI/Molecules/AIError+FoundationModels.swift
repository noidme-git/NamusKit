import Foundation
import FoundationModels

extension AIError {
    /// An error the Foundation Models framework threw, in this kit's terms.
    ///
    /// - Parameters:
    ///   - error: What the framework threw.
    ///   - availability: The model's availability, read only when the framework says the model's assets are
    ///     missing, to say why.
    ///   - now: The time, read only when the framework says when a rate limit resets, to say how long that is.
    init(foundationModelsError error: any Error, availability: () -> ModelAvailability, now: () -> Date) {
        switch error {
        case let error as AIError:
            self = error
        case is CancellationError:
            self = .cancelled
        case let error as LanguageModelSession.ToolCallError:
            self = error.underlyingError is CancellationError ? .cancelled : .toolFailed(name: error.tool.name)
        case let error as LanguageModelSession.GenerationError:
            self = AIError(error, availability: availability)
        case is GenerationSchema.SchemaError:
            self = .unsupportedRequest
        default:
            // From iOS 27 and macOS 27 the framework throws newer error types in place of `GenerationError`. This is
            // a check for the newer system, not an older one: the kit still has one code path from 26 up.
            if #available(iOS 27.0, macOS 27.0, *),
               let newer = AIError(newerFrameworkError: error, availability: availability, now: now) {
                self = newer
            } else {
                self = .generationFailed
            }
        }
    }

    /// The reason a model is unavailable when the framework reports that its assets are missing: the reason its
    /// availability gives, or ``ModelAvailability/Reason/notReady`` while it still says it's available.
    static func reasonAssetsAreMissing(_ availability: ModelAvailability) -> ModelAvailability.Reason {
        if case .unavailable(let reason) = availability {
            return reason
        }
        return .notReady
    }

    /// How long from `now` until `date`, or zero once it has passed.
    static func delay(until date: Date, from now: Date) -> Duration {
        .seconds(max(0, date.timeIntervalSince(now)))
    }

    private init(_ error: LanguageModelSession.GenerationError, availability: () -> ModelAvailability) {
        switch error {
        case .exceededContextWindowSize:
            self = .contextSizeExceeded
        case .assetsUnavailable:
            self = .unavailable(Self.reasonAssetsAreMissing(availability()))
        case .guardrailViolation:
            self = .guardrailViolation
        case .unsupportedGuide:
            self = .unsupportedRequest
        case .unsupportedLanguageOrLocale:
            self = .unsupportedLanguage
        case .decodingFailure:
            self = .decodingFailed
        case .rateLimited:
            self = .rateLimited(retryAfter: nil)
        case .concurrentRequests:
            self = .busy
        case .refusal:
            self = .refusal
        @unknown default:
            self = .generationFailed
        }
    }

    /// The errors the framework throws from iOS 27 and macOS 27, or nil for an error that isn't one of them.
    @available(iOS 27.0, macOS 27.0, *)
    private init?(newerFrameworkError error: any Error, availability: () -> ModelAvailability, now: () -> Date) {
        switch error {
        case let error as LanguageModelError:
            self = AIError(error, now: now)
        case let error as SystemLanguageModel.Error:
            self = AIError(error, availability: availability)
        case let error as LanguageModelSession.Error:
            self = AIError(error)
        case is GeneratedContent.ParsingError:
            self = .decodingFailed
        default:
            return nil
        }
    }

    @available(iOS 27.0, macOS 27.0, *)
    private init(_ error: LanguageModelError, now: () -> Date) {
        switch error {
        case .contextSizeExceeded:
            self = .contextSizeExceeded
        case .rateLimited(let limit):
            self = .rateLimited(retryAfter: limit.resetDate.map { Self.delay(until: $0, from: now()) })
        case .guardrailViolation:
            self = .guardrailViolation
        case .refusal:
            self = .refusal
        case .unsupportedCapability, .unsupportedTranscriptContent, .unsupportedGenerationGuide:
            self = .unsupportedRequest
        case .unsupportedLanguageOrLocale:
            self = .unsupportedLanguage
        case .timeout:
            self = .timedOut
        @unknown default:
            self = .generationFailed
        }
    }

    @available(iOS 27.0, macOS 27.0, *)
    private init(_ error: SystemLanguageModel.Error, availability: () -> ModelAvailability) {
        switch error {
        case .assetsUnavailable:
            self = .unavailable(Self.reasonAssetsAreMissing(availability()))
        @unknown default:
            self = .generationFailed
        }
    }

    @available(iOS 27.0, macOS 27.0, *)
    private init(_ error: LanguageModelSession.Error) {
        switch error {
        case .concurrentRequests, .transcriptMutationWhileResponding:
            self = .busy
        @unknown default:
            self = .generationFailed
        }
    }
}
