import Foundation
import FoundationModels
import Testing
@testable import NamusKitAI

struct FrameworkErrorTests {
    private typealias GenerationError = LanguageModelSession.GenerationError
    private let context = GenerationError.Context(debugDescription: "test")

    private func translated(_ error: any Error, availability: ModelAvailability = .available) -> AIError {
        AIError(foundationModelsError: error) { availability }
    }

    /// Each of the framework's generation errors says what went wrong.
    @Test func generationErrorsSayWhatWentWrong() {
        #expect(translated(GenerationError.exceededContextWindowSize(context)) == .contextWindowExceeded)
        #expect(translated(GenerationError.guardrailViolation(context)) == .guardrailViolation)
        #expect(translated(GenerationError.refusal(.init(transcriptEntries: []), context)) == .refusal)
        #expect(translated(GenerationError.unsupportedLanguageOrLocale(context)) == .unsupportedLanguage)
        #expect(translated(GenerationError.unsupportedGuide(context)) == .unsupportedRequest)
        #expect(translated(GenerationError.decodingFailure(context)) == .decodingFailed)
        #expect(translated(GenerationError.rateLimited(context)) == .rateLimited)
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
        #expect(translated(missing, availability: .available) == .unavailable(.modelNotReady))
    }

    /// Availability is read only when the framework says the assets are missing.
    @Test func availabilityIsReadOnlyForMissingAssets() {
        let failure = AIError(foundationModelsError: GenerationError.guardrailViolation(context)) {
            Issue.record("availability was read")
            return .available
        }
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
        )) == .contextWindowExceeded)
        let limited = LanguageModelError.rateLimited(.init(resetDate: nil, debugDescription: "test"))
        #expect(translated(limited) == .rateLimited)
        let flagged = LanguageModelError.guardrailViolation(.init(debugDescription: "test"))
        #expect(translated(flagged) == .guardrailViolation)
        #expect(translated(LanguageModelError.refusal(.init(explanation: "no", debugDescription: "test"))) == .refusal)
        #expect(translated(LanguageModelError.unsupportedLanguageOrLocale(
            .init(languageCode: Locale.LanguageCode("hi"), debugDescription: "test")
        )) == .unsupportedLanguage)
        #expect(translated(LanguageModelError.unsupportedGenerationGuide(
            .init(schemaName: nil, debugDescription: "test")
        )) == .unsupportedRequest)
        #expect(translated(LanguageModelError.timeout(.init(debugDescription: "test"))) == .timedOut)
        #expect(translated(LanguageModelSession.Error.concurrentRequests) == .busy)
        #expect(translated(GeneratedContent.ParsingError(rawContent: "{", debugDescription: "test")) == .decodingFailed)
    }

    /// From iOS 27 and macOS 27, missing assets still say why the model is unavailable.
    @available(iOS 27.0, macOS 27.0, *)
    @Test func newerMissingAssetsSayWhyTheModelIsUnavailable() {
        let missing = SystemLanguageModel.Error.assetsUnavailable(.init(debugDescription: "test"))
        #expect(translated(missing, availability: .unavailable(.notEnabled)) == .unavailable(.notEnabled))
        #expect(translated(missing, availability: .available) == .unavailable(.modelNotReady))
    }
}

struct RetryTests {
    /// Asking again can help when the model was busy, limited, slow, not ready yet or failed for an unknown reason.
    @Test(arguments: [
        AIError.busy, .rateLimited, .timedOut, .decodingFailed, .generationFailed, .unavailable(.modelNotReady)
    ])
    func passingProblemsAreRetryable(_ error: AIError) {
        #expect(error.isRetryable)
    }

    /// Asking again can't help when the request itself is the problem, or the person has to change something first.
    @Test(arguments: [
        AIError.guardrailViolation, .refusal, .unsupportedLanguage, .contextWindowExceeded, .unsupportedRequest,
        .toolFailed(name: "weather"), .invalidTemplate, .missingValue(placeholder: "note"),
        .unexpectedValue(placeholder: "note"), .cancelled, .unavailable(.deviceNotEligible),
        .unavailable(.notEnabled), .unavailable(.other)
    ])
    func lastingProblemsAreNotRetryable(_ error: AIError) {
        #expect(error.isRetryable == false)
    }
}
