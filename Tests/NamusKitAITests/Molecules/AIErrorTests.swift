import Foundation
import FoundationModels
import Testing
@testable import NamusKitAI

struct FrameworkErrorTests {
    private typealias GenerationError = LanguageModelSession.GenerationError
    private let context = GenerationError.Context(debugDescription: "test")
    private let noon = Date(timeIntervalSince1970: 1_800_000_000)

    private func translated(_ error: any Error, availability: ModelAvailability = .available) -> AIError {
        AIError(foundationModelsError: error, availability: { availability }, now: { noon })
    }

    /// Each of the framework's generation errors says what went wrong.
    @Test func generationErrorsSayWhatWentWrong() {
        #expect(translated(GenerationError.exceededContextWindowSize(context)) == .contextSizeExceeded)
        #expect(translated(GenerationError.guardrailViolation(context)) == .guardrailViolation)
        #expect(translated(GenerationError.refusal(.init(transcriptEntries: []), context)) == .refusal)
        #expect(translated(GenerationError.unsupportedLanguageOrLocale(context)) == .unsupportedLanguage)
        #expect(translated(GenerationError.unsupportedGuide(context)) == .unsupportedRequest)
        #expect(translated(GenerationError.decodingFailure(context)) == .decodingFailed)
        #expect(translated(GenerationError.rateLimited(context)) == .rateLimited(retryAfter: nil))
        #expect(translated(GenerationError.concurrentRequests(context)) == .busy)
    }

    /// Missing model assets say why the model is unavailable, from its availability.
    @Test(arguments: ModelAvailability.Reason.allCases)
    func missingAssetsSayWhyTheModelIsUnavailable(_ reason: ModelAvailability.Reason) {
        let missing = GenerationError.assetsUnavailable(context)
        #expect(translated(missing, availability: .unavailable(reason)) == .unavailable(reason))
    }

    /// While the model still says it's available, missing assets mean it isn't ready yet.
    @Test func missingAssetsOfAnAvailableModelMeanItIsNotReady() {
        let missing = GenerationError.assetsUnavailable(context)
        #expect(translated(missing, availability: .available) == .unavailable(.notReady))
    }

    /// Availability is read only when the framework says the assets are missing, and the clock only when it says
    /// when a rate limit resets.
    @Test func availabilityAndTheClockAreReadOnlyWhenNeeded() {
        let failure = AIError(
            foundationModelsError: GenerationError.guardrailViolation(context),
            availability: {
                Issue.record("availability was read")
                return .available
            },
            now: {
                Issue.record("the clock was read")
                return noon
            }
        )
        #expect(failure == .guardrailViolation)
    }

    /// A tool's failure names the tool; a tool cancelled with its task is a cancellation.
    @Test func aToolsFailureNamesTheTool() {
        let failed = LanguageModelSession.ToolCallError(tool: WeatherTool(), underlyingError: FixtureError.offline)
        #expect(translated(failed) == .toolFailed(name: "weather"))
        let cancelled = LanguageModelSession.ToolCallError(tool: WeatherTool(), underlyingError: CancellationError())
        #expect(translated(cancelled) == .cancelled)
    }

    /// A schema the framework can't build is an unsupported request.
    @Test func anInvalidSchemaIsAnUnsupportedRequest() {
        let duplicate = GenerationSchema.SchemaError.duplicateType(
            schema: nil,
            type: "Trip",
            context: .init(debugDescription: "test")
        )
        #expect(translated(duplicate) == .unsupportedRequest)
    }

    /// A cancellation is a cancellation, the kit's own errors pass through, and anything else is a generation
    /// failure.
    @Test func otherErrorsKeepTheirMeaningOrAreGenerationFailures() {
        #expect(translated(CancellationError()) == .cancelled)
        #expect(translated(AIError.busy) == .busy)
        #expect(translated(AIError.toolFailed(name: "weather")) == .toolFailed(name: "weather"))
        #expect(translated(URLError(.timedOut)) == .generationFailed)
        #expect(translated(FixtureError.offline) == .generationFailed)
    }

    /// From iOS 27 and macOS 27 the framework throws newer errors; each says what went wrong just the same.
    @available(iOS 27.0, macOS 27.0, *)
    @Test func newerFrameworkErrorsSayWhatWentWrong() {
        #expect(translated(LanguageModelError.contextSizeExceeded(
            .init(contextSize: 4_096, tokenCount: 5_000, debugDescription: "test")
        )) == .contextSizeExceeded)
        let limited = LanguageModelError.rateLimited(.init(resetDate: nil, debugDescription: "test"))
        #expect(translated(limited) == .rateLimited(retryAfter: nil))
        let flagged = LanguageModelError.guardrailViolation(.init(debugDescription: "test"))
        #expect(translated(flagged) == .guardrailViolation)
        #expect(translated(LanguageModelError.refusal(.init(explanation: "no", debugDescription: "test"))) == .refusal)
        #expect(translated(LanguageModelError.unsupportedLanguageOrLocale(
            .init(languageCode: Locale.LanguageCode("hi"), debugDescription: "test")
        )) == .unsupportedLanguage)
        #expect(translated(LanguageModelError.unsupportedGenerationGuide(
            .init(schemaName: nil, debugDescription: "test")
        )) == .unsupportedRequest)
        #expect(translated(LanguageModelError.unsupportedCapability(
            .init(capability: .vision, debugDescription: "test")
        )) == .unsupportedRequest)
        #expect(translated(LanguageModelError.unsupportedTranscriptContent(
            .init(unsupportedContent: [], debugDescription: "test")
        )) == .unsupportedRequest)
        #expect(translated(LanguageModelError.timeout(.init(debugDescription: "test"))) == .timedOut)
        #expect(translated(LanguageModelSession.Error.concurrentRequests) == .busy)
        #expect(translated(LanguageModelSession.Error.transcriptMutationWhileResponding) == .busy)
        #expect(translated(GeneratedContent.ParsingError(rawContent: "{", debugDescription: "test")) == .decodingFailed)
    }

    /// From iOS 27 and macOS 27, a rate limit says how long until it resets, measured by the clock, and a reset
    /// that has passed means no wait.
    @available(iOS 27.0, macOS 27.0, *)
    @Test func newerRateLimitsSayHowLongToWait() {
        let later = LanguageModelError.rateLimited(.init(resetDate: noon + 90, debugDescription: "test"))
        #expect(translated(later) == .rateLimited(retryAfter: .seconds(90)))
        let passed = LanguageModelError.rateLimited(.init(resetDate: noon - 5, debugDescription: "test"))
        #expect(translated(passed) == .rateLimited(retryAfter: .zero))
    }

    /// From iOS 27 and macOS 27, missing assets still say why the model is unavailable.
    @available(iOS 27.0, macOS 27.0, *)
    @Test func newerMissingAssetsSayWhyTheModelIsUnavailable() {
        let missing = SystemLanguageModel.Error.assetsUnavailable(.init(debugDescription: "test"))
        #expect(translated(missing, availability: .unavailable(.notEnabled)) == .unavailable(.notEnabled))
        #expect(translated(missing, availability: .available) == .unavailable(.notReady))
    }
}

struct RetryTests {
    /// Asking again can help when the model was busy, limited, slow, not ready yet or failed for an unknown reason.
    @Test(arguments: [
        AIError.busy, .rateLimited(retryAfter: nil), .rateLimited(retryAfter: .seconds(30)), .timedOut, .decodingFailed,
        .generationFailed, .unavailable(.notReady)
    ])
    func passingProblemsAreRetryable(_ error: AIError) {
        #expect(error.isRetryable)
    }

    /// A rate limit says how long to wait when the system said; no other error does.
    @Test func onlyARateLimitSaysHowLongToWait() {
        #expect(AIError.rateLimited(retryAfter: .seconds(30)).retryAfter == .seconds(30))
        #expect(AIError.rateLimited(retryAfter: nil).retryAfter == nil)
        #expect(AIError.busy.retryAfter == nil)
        #expect(AIError.timedOut.retryAfter == nil)
    }

    /// Asking again can't help when the request itself is the problem, or the person has to change something first.
    @Test(arguments: [
        AIError.guardrailViolation, .refusal, .unsupportedLanguage, .contextSizeExceeded, .unsupportedRequest,
        .toolFailed(name: "weather"), .invalidTemplate, .missingValue(placeholder: "note"),
        .unexpectedValue(placeholder: "note"), .cancelled, .unavailable(.deviceNotEligible),
        .unavailable(.notEnabled), .unavailable(.other)
    ])
    func lastingProblemsAreNotRetryable(_ error: AIError) {
        #expect(error.isRetryable == false)
    }
}
