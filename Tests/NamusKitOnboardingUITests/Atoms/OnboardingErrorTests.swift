import Testing
@testable import NamusKitOnboardingUI

@Suite("Onboarding errors")
struct OnboardingErrorTests {
    @Test("A failed request names its permission in logs", arguments: Permission.allCases)
    func logDescription(permission: Permission) {
        let error = OnboardingError.requestFailed(permission)
        #expect(error.logDescription == "OnboardingError.requestFailed \(permission)")
    }
}
