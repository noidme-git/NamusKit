import FoundationModels

extension AIError {
    /// An error the Foundation Models framework threw, in this kit's terms.
    ///
    /// - Parameters:
    ///   - error: What the framework threw.
    ///   - availability: The model's availability, read only when the framework says the model's assets are
    ///     missing, to say why.
    init(foundationModelsError error: any Error, availability: () -> ModelAvailability) {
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
               let newer = AIError(newerFrameworkError: error, availability: availability) {
                self = newer
            } else {
                self = .generationFailed
            }
        }
    }

    /// The reason a model is unavailable when the framework reports that its assets are missing: the reason its
    /// availability gives, or ``ModelAvailability/Reason/modelNotReady`` while it still says it's available.
    static func reasonAssetsAreMissing(_ availability: ModelAvailability) -> ModelAvailability.Reason {
        if case .unavailable(let reason) = availability {
            return reason
        }
        return .modelNotReady
    }

    private init(_ error: LanguageModelSession.GenerationError, availability: () -> ModelAvailability) {
        switch error {
        case .exceededContextWindowSize:
            self = .contextWindowExceeded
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
            self = .rateLimited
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
    private init?(newerFrameworkError error: any Error, availability: () -> ModelAvailability) {
        switch error {
        case let error as LanguageModelError:
            self = AIError(error)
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
    private init(_ error: LanguageModelError) {
        switch error {
        case .contextSizeExceeded:
            self = .contextWindowExceeded
        case .rateLimited:
            self = .rateLimited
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
