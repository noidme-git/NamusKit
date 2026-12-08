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

    /// The log names the framework's error by type and case, never by the text the error carries.
    @Test func theLogNamesTheErrorWithoutItsText() {
        let error = LanguageModelSession.GenerationError.guardrailViolation(.init(debugDescription: "secret words"))
        let name = OnDeviceSession.name(of: error)
        #expect(name.hasPrefix("FoundationModels.LanguageModelSession.GenerationError"))
        #expect(name.contains("secret") == false)
    }

    /// A case without a payload is named too, unless its type writes its own description, which could carry text;
    /// anything that isn't an enum is named by its type.
    @Test func casesWithoutAPayloadAreNamedOnlyWhenThatIsSafe() {
        #expect(OnDeviceSession.name(of: FixtureError.offline).hasSuffix("FixtureError.offline"))
        let described = OnDeviceSession.name(of: DescribedError.leaked)
        #expect(described.hasSuffix("DescribedError"))
        #expect(described.contains("secret") == false)
        #expect(OnDeviceSession.name(of: URLError(.timedOut)).hasSuffix(".URLError"))
    }
}
