import Foundation
import NamusKitCore
import Testing
@testable import NamusKitOnboardingUI

extension OnboardingModelTests {
    // MARK: Skipping

    @Test("Skipping an optional step records it as skipped")
    func skipOptional() async {
        let model = world.model()
        await model.start()
        model.advance()
        model.skip()
        #expect(model.currentStep == .permission(.notifications))
        #expect(world.savedProgress?.outcome(of: .profile) == .skipped)
    }

    @Test("A required step can't be skipped")
    func skipRequired() async {
        let model = world.model()
        await model.start()
        model.skip()
        model.skipAhead()
        #expect(model.currentStep == .welcome)
        #expect(!model.progress.hasBegun)
    }

    @Test("Every permission step can be skipped, without asking")
    func skipPermission() async {
        let model = world.model()
        await model.start()
        model.advance()
        model.advance()
        #expect(model.canSkip)
        model.skip()
        #expect(model.currentStep == .permission(.contacts))
        #expect(world.notifications.requestCount == 0)
    }

    @Test("Skipping ahead skips every optional step up to the first required one")
    func skipAheadStopsAtARequiredStep() async {
        let model = world.model()
        await model.start()
        model.advance()
        model.skipAhead()
        #expect(model.currentStep == .finish)
        let skipped: [OnboardingStep] = [
            .profile, .permission(.notifications), .permission(.contacts), .permission(.location)
        ]
        for step in skipped {
            #expect(world.savedProgress?.outcome(of: step) == .skipped)
        }
        #expect(model.canGoBack)
        model.goBack()
        #expect(model.currentStep == .profile)
    }

    @Test("Skipping ahead stops at a required step of the app's own in the middle")
    func skipAheadStopsAtACustomStep() async {
        let policy = OnboardingPolicy(
            steps: [.welcome, .permission(.notifications), .custom("terms"), .permission(.location), .finish],
            optionalSteps: [.welcome]
        )
        let model = world.model(policy)
        await model.start()
        model.skipAhead()
        #expect(model.currentStep == .custom("terms"))
        #expect(model.progress.outcome(of: .permission(.location)) == nil)
    }

    @Test("Skipping ahead with nothing required left finishes")
    func skipAheadFinishes() async {
        let model = world.model(OnboardingPolicy(steps: [.welcome, .permission(.location)], optionalSteps: [.welcome]))
        await model.start()
        model.skipAhead()
        #expect(model.isFinished)
        #expect(world.savedProgress?.outcome(of: .permission(.location)) == .skipped)
    }

    @Test("Skipping ahead keeps what the person did at steps they went back past")
    func skipAheadKeepsCompletedSteps() async {
        let policy = OnboardingPolicy(
            steps: [.welcome, .profile, .custom("theme")],
            optionalSteps: [.welcome, .profile]
        )
        let model = world.model(policy)
        await model.start()
        model.advance()
        model.advance()
        model.goBack()
        model.goBack()
        #expect(model.currentStep == .welcome)
        model.skipAhead()
        #expect(model.currentStep == .custom("theme"))
        #expect(model.progress.outcome(of: .welcome) == .completed)
        #expect(model.progress.outcome(of: .profile) == .completed)
    }

    @Test("Skipping ahead from a permission the person allowed and went back to keeps it completed")
    func skipAheadKeepsAnAllowedPermission() async {
        let policy = OnboardingPolicy(steps: [.welcome, .permission(.notifications), .permission(.location), .finish])
        let model = world.model(policy)
        await model.start()
        model.advance()
        await model.requestPermission()
        #expect(model.currentStep == .permission(.location))
        model.goBack()
        #expect(model.currentStep == .permission(.notifications))
        model.skipAhead()
        #expect(model.currentStep == .finish)
        #expect(world.savedProgress?.outcome(of: .permission(.notifications)) == .completed)
        #expect(world.savedProgress?.outcome(of: .permission(.location)) == .skipped)
    }

    // MARK: Going back

    @Test("Going back shows the step before, and going on again shows the steps after it again")
    func goBackAndForward() async {
        let model = world.model()
        await model.start()
        model.advance()
        model.advance()
        #expect(model.currentStep == .permission(.notifications))
        model.goBack()
        #expect(model.currentStep == .profile)
        model.goBack()
        #expect(model.currentStep == .welcome)
        #expect(!model.canGoBack)
        model.goBack()
        #expect(model.currentStep == .welcome)
        model.advance()
        #expect(model.currentStep == .profile)
        model.advance()
        #expect(model.currentStep == .permission(.notifications))
    }

    @Test("Going back doesn't reach steps done in an earlier session")
    func goBackStaysInTheSession() async {
        let first = world.model()
        await first.start()
        first.advance()
        let second = world.model()
        await second.start()
        #expect(second.currentStep == .profile)
        #expect(!second.canGoBack)
    }
}
