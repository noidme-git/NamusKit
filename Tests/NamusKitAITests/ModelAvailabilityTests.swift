import FoundationModels
import Testing
@testable import NamusKitAI

struct ModelAvailabilityTests {
    /// The framework's availability reads as the kit's, reason for reason.
    @Test func theFrameworksAvailabilityReadsAsTheKits() {
        #expect(ModelAvailability(SystemLanguageModel.Availability.available) == .available)
        #expect(ModelAvailability(.unavailable(.deviceNotEligible)) == .unavailable(.deviceNotEligible))
        #expect(ModelAvailability(.unavailable(.appleIntelligenceNotEnabled)) == .unavailable(.notEnabled))
        #expect(ModelAvailability(.unavailable(.modelNotReady)) == .unavailable(.modelNotReady))
    }

    /// A ready model is available.
    @Test func aReadyModelIsAvailable() {
        #expect(ModelAvailability.available.isAvailable)
    }

    /// No other model is: not one on an ineligible device, turned off, downloading, or out for a reason the kit
    /// doesn't know.
    @Test(arguments: ModelAvailability.Reason.allCases)
    func anUnavailableModelIsNotAvailable(_ reason: ModelAvailability.Reason) {
        #expect(ModelAvailability.unavailable(reason).isAvailable == false)
    }
}
