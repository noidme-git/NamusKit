import FoundationModels
import Testing
@testable import NamusKitAI

@Suite struct ResponseOptionsTests {
    /// By default every choice is the model's.
    @Test func theDefaultsLeaveEveryChoiceToTheModel() {
        let options = ResponseOptions()
        #expect(options.sampling == .automatic)
        #expect(options.temperature == nil)
        #expect(options.maximumResponseTokens == nil)
        #expect(GenerationOptions(options) == GenerationOptions())
    }

    /// Each choice reaches the framework as the same choice.
    @Test func choicesReachTheFrameworkUnchanged() {
        #expect(
            GenerationOptions(ResponseOptions(sampling: .greedy, temperature: 0.2, maximumResponseTokens: 600))
                == GenerationOptions(samplingMode: .greedy, temperature: 0.2, maximumResponseTokens: 600)
        )
        #expect(
            GenerationOptions(ResponseOptions(sampling: .random(top: 40, seed: 7)))
                == GenerationOptions(samplingMode: .random(top: 40, seed: 7))
        )
        #expect(
            GenerationOptions(ResponseOptions(sampling: .random(probabilityThreshold: 0.9)))
                == GenerationOptions(samplingMode: .random(probabilityThreshold: 0.9))
        )
    }

    /// The same options are equal, so a test can check what a feature asked for.
    @Test func theSameOptionsAreEqual() {
        #expect(ResponseOptions(sampling: .greedy) == ResponseOptions(sampling: .greedy))
        #expect(ResponseOptions(sampling: .random(top: 40)) != ResponseOptions(sampling: .random(top: 40, seed: 1)))
        #expect(ResponseOptions(maximumResponseTokens: 600) != ResponseOptions())
    }
}
