import Testing
@testable import NamusKitOnboardingUI

@Suite("Steps have stable identifiers the saved progress remembers them by")
struct OnboardingStepTests {
    @Test(
        "Each step's identifier",
        arguments: [
            (OnboardingStep.welcome, "welcome"),
            (.profile, "profile"),
            (.permission(.notifications), "permission.notifications"),
            (.permission(.contacts), "permission.contacts"),
            (.permission(.location), "permission.location"),
            (.custom("theme"), "custom.theme"),
            (.finish, "finish"),
        ]
    )
    func identifiers(step: OnboardingStep, id: String) {
        #expect(step.id == id)
    }

    @Test("No two steps share an identifier, even a custom one named like a built-in step")
    func identifiersAreUnique() {
        let steps: [OnboardingStep] = [
            .welcome, .profile, .finish, .custom("welcome"), .custom("finish"), .custom("permission.location"),
        ] + Permission.allCases.map(OnboardingStep.permission)
        #expect(Set(steps.map(\.id)).count == steps.count)
    }

    @Test("Only a permission step has a permission")
    func permissionOfAStep() {
        #expect(OnboardingStep.permission(.location).permission == .location)
        for step in [OnboardingStep.welcome, .profile, .custom("theme"), .finish] {
            #expect(step.permission == nil)
        }
    }
}
