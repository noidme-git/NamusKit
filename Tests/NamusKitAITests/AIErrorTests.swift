import Foundation
import FoundationModels
import Testing
@testable import NamusKitAI

/// A tool for the error tests: it only has to have a name.
private struct LookupTool: Tool {
    let name = "lookup"
    let description = "Looks a word up."

    @Generable
    struct Arguments {
        @Guide(description: "The word to look up")
        var word: String
    }

    func call(arguments: Arguments) async throws -> String {
        arguments.word
    }
}

private enum LookupProblem: Error {
    case offline
}

/// An error whose description carries text, as a framework's might.
private enum ChattyProblem: Error, CustomStringConvertible {
    case leaked

    var description: String {
        "secret words"
    }
}

@Suite struct FrameworkErrorTests {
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

    /// Missing model assets say why the model is unavailable, from its availability; while it still says it's
    /// available, the model isn't ready yet.
    @Test func missingAssetsSayWhyTheModelIsUnavailable() {
        let missing = GenerationError.assetsUnavailable(context)
        for reason in ModelAvailability.Reason.allCases {
            #expect(translated(missing, availability: .unavailable(reason)) == .unavailable(reason), "\(reason)")
        }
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
        let failed = LanguageModelSession.ToolCallError(tool: LookupTool(), underlyingError: LookupProblem.offline)
        #expect(translated(failed) == .toolFailed(name: "lookup"))
        let cancelled = LanguageModelSession.ToolCallError(tool: LookupTool(), underlyingError: CancellationError())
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
        #expect(translated(AIError.toolFailed(name: "lookup")) == .toolFailed(name: "lookup"))
        #expect(translated(URLError(.timedOut)) == .generationFailed)
        #expect(translated(LookupProblem.offline) == .generationFailed)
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

@Suite struct RetryTests {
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
        .toolFailed(name: "lookup"), .invalidTemplate, .missingValue(placeholder: "note"),
        .unexpectedValue(placeholder: "note"), .cancelled, .unavailable(.deviceNotEligible),
        .unavailable(.notEnabled), .unavailable(.other)
    ])
    func lastingProblemsAreNotRetryable(_ error: AIError) {
        #expect(!error.isRetryable)
    }
}

@Suite struct ErrorNameTests {
    /// The log names the framework's error by type and case, never by the text the error carries.
    @Test func theLogNamesTheErrorWithoutItsText() {
        let error = LanguageModelSession.GenerationError.guardrailViolation(.init(debugDescription: "secret words"))
        let name = OnDeviceSession.name(of: error)
        #expect(name.hasPrefix("FoundationModels.LanguageModelSession.GenerationError"))
        #expect(!name.contains("secret"))
    }

    /// A case without a payload is named too, unless its type writes its own description, which could carry text;
    /// anything that isn't an enum is named by its type.
    @Test func casesWithoutAPayloadAreNamedOnlyWhenThatIsSafe() {
        #expect(OnDeviceSession.name(of: LookupProblem.offline).hasSuffix("LookupProblem.offline"))
        let chatty = OnDeviceSession.name(of: ChattyProblem.leaked)
        #expect(chatty.hasSuffix("ChattyProblem"))
        #expect(!chatty.contains("secret"))
        #expect(OnDeviceSession.name(of: URLError(.timedOut)).hasSuffix(".URLError"))
    }
}
