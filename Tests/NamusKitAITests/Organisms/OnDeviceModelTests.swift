import Foundation
import FoundationModels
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
    /// A model given no log only translates a failure. What a failure writes to a log is in ``LogCoverageTests``.
    @Test func withoutALogAFailureIsOnlyTranslated() {
        let noon = Date(timeIntervalSince1970: 1_800_000_000)
        let error = LanguageModelSession.GenerationError.refusal(
            .init(transcriptEntries: []),
            .init(debugDescription: "test")
        )
        let model = OnDeviceModel()
        let failure = OnDeviceSession.failure(
            from: error,
            of: .text,
            availability: { .available },
            log: model.log,
            now: { noon }
        )
        #expect(failure == .refusal)
    }
}
