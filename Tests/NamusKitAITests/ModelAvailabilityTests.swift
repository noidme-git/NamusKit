import FoundationModels
import Testing
@testable import NamusKitAI

@Suite struct ModelAvailabilityTests {
    /// The framework's availability reads as the kit's, reason for reason.
    @Test func theFrameworksAvailabilityReadsAsTheKits() {
        #expect(ModelAvailability(SystemLanguageModel.Availability.available) == .available)
        #expect(ModelAvailability(.unavailable(.deviceNotEligible)) == .unavailable(.deviceNotEligible))
        #expect(ModelAvailability(.unavailable(.appleIntelligenceNotEnabled)) == .unavailable(.notEnabled))
        #expect(ModelAvailability(.unavailable(.modelNotReady)) == .unavailable(.modelNotReady))
    }

    /// Only a ready model is available: not one on an ineligible device, turned off, downloading, or out for a reason
    /// the kit doesn't know.
    @Test func onlyAReadyModelIsAvailable() {
        #expect(ModelAvailability.available.isAvailable)
        for reason in ModelAvailability.Reason.allCases {
            #expect(!ModelAvailability.unavailable(reason).isAvailable, "\(reason)")
        }
    }
}
