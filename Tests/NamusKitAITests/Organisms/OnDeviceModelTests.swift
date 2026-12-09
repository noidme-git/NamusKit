import Foundation
import FoundationModels
import NamusKitCore
import Testing
@testable import NamusKitAI

// The system's model itself needs Apple Intelligence on the machine, so these cover only what runs without it.

struct OnDeviceModelTests {
    /// Each use case reaches the framework as the same use case.
    @Test func useCasesReachTheFrameworkUnchanged() {
        #expect(OnDeviceModel.UseCase.general.frameworkUseCase == .general)
        #expect(OnDeviceModel.UseCase.contentTagging.frameworkUseCase == .contentTagging)
    }

    /// Each choice of guardrails reaches the framework as the same choice.
    @Test func guardrailsReachTheFrameworkUnchanged() {
        #expect(OnDeviceModel.Guardrails.standard.frameworkName == .default)
        #expect(
            OnDeviceModel.Guardrails.permissiveContentTransformations.frameworkName == .permissiveContentTransformations
        )
    }

    /// Options outside their ranges fail as unsupported before the framework is asked, whatever the model's
    /// availability. Options that aren't numbers are left to the option tests: if this check broke, the framework
    /// would stop the test process on them.
    @Test(arguments: OptionSamples.outOfRange)
    func optionsOutsideTheirRangesAreTurnedAway(_ options: ResponseOptions) async {
        let session = OnDeviceModel().makeSession()
        await #expect(throws: AIError.unsupportedRequest) {
            try await session.respond(to: "x", options: options)
        }
        await #expect(throws: AIError.unsupportedRequest) {
            try await session.respond(to: "x", generating: String.self, options: options)
        }
        await #expect(throws: AIError.unsupportedRequest) {
            try await session.streamResponse(to: "x", options: options).collect()
        }
    }
}

struct OnDeviceFailureTests {
    private let noon = Date(timeIntervalSince1970: 1_800_000_000)

    /// `error` as a session of a model given a log over `sink` translates it: the app's log has its own category, and
    /// dates entries by the test's clock.
    private func failure(_ error: any Error, loggingTo sink: InMemoryLogSink) -> AIError {
        let model = OnDeviceModel(log: Log(category: "app", sink: sink, now: { noon }))
        return OnDeviceSession.failure(from: error, availability: { .available }, log: model.log, now: { noon })
    }

    /// A failure the framework threw is logged once: a warning under the "ai" category, dated by the log's clock,
    /// naming the error by type and case and never by the text it carries.
    @Test func aFrameworkFailureIsLoggedWithoutItsText() {
        let sink = InMemoryLogSink()
        let error = LanguageModelSession.GenerationError.guardrailViolation(.init(debugDescription: "secret words"))
        #expect(failure(error, loggingTo: sink) == .guardrailViolation)
        #expect(sink.entries == [
            LogEntry(
                level: .warning,
                category: "ai",
                message: "A response failed with AIError.guardrailViolation, "
                    + "from LanguageModelSession.GenerationError.guardrailViolation",
                date: noon
            )
        ])
    }

    /// A failure the framework passes on as an NSError is logged by its domain and code, never its description.
    @Test func aFrameworkNSErrorIsLoggedByDomainAndCode() {
        let sink = InMemoryLogSink()
        let error = NSError(
            domain: "FoundationModels.LanguageModelError",
            code: -1,
            userInfo: [NSLocalizedDescriptionKey: "secret words"]
        )
        #expect(failure(error, loggingTo: sink) == .generationFailed)
        #expect(sink.entries.map(\.message) == [
            "A response failed with AIError.generationFailed, from FoundationModels.LanguageModelError -1"
        ])
    }

    /// A cancellation, or an error the kit threw itself, isn't logged.
    @Test func cancellationsAndTheKitsOwnErrorsAreNotLogged() {
        let sink = InMemoryLogSink()
        let cancelledTool = LanguageModelSession.ToolCallError(
            tool: WeatherTool(),
            underlyingError: CancellationError()
        )
        #expect(failure(CancellationError(), loggingTo: sink) == .cancelled)
        #expect(failure(cancelledTool, loggingTo: sink) == .cancelled)
        #expect(failure(AIError.unsupportedRequest, loggingTo: sink) == .unsupportedRequest)
        #expect(sink.entries.isEmpty)
    }

    /// A model given no log only translates a failure.
    @Test func withoutALogAFailureIsOnlyTranslated() {
        let error = LanguageModelSession.GenerationError.refusal(
            .init(transcriptEntries: []),
            .init(debugDescription: "test")
        )
        let model = OnDeviceModel()
        #expect(OnDeviceSession.failure(from: error, availability: { .available }, log: model.log, now: { noon })
            == .refusal)
    }
}
