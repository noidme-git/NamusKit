import Foundation
import NamusKitCore
import NamusKitUI
import Testing
@testable import NamusKitOnboardingUI

@MainActor
@Suite("The onboarding model walks the person through the steps and remembers where they got to")
struct OnboardingModelTests {
    let world = World()

    // MARK: Starting and resuming

    @Test("A new person starts at the first step, with every step ahead")
    func startsAtTheFirstStep() async {
        let model = world.model()
        #expect(!model.isFinished)
        #expect(model.currentStep == nil)
        await model.start()
        #expect(model.currentStep == .welcome)
        #expect(model.visibleSteps == World.fullFlow.steps)
        #expect(!model.canSkip)
        #expect(!model.canGoBack)
        #expect(model.currentPermissionState == nil)
    }

    @Test("Starting reads every permission the flow asks for")
    func startReadsStatuses() async {
        let world = World(notifications: .limited, location: .denied)
        let model = world.model()
        #expect(model.permissionState(for: .notifications) == nil)
        await model.start()
        #expect(model.permissionState(for: .notifications)?.status == .limited)
        #expect(model.permissionState(for: .contacts)?.status == .notDetermined)
        #expect(model.permissionState(for: .location)?.status == .denied)
    }

    @Test("Whether onboarding is finished is known as the model is made, before starting")
    func finishedIsKnownAtOnce() async throws {
        var progress = OnboardingProgress()
        progress.markFinished()
        world.store.save(try JSONEncoder().encode(progress), to: World.key)
        let model = world.model()
        #expect(model.isFinished)
        await model.start()
        #expect(model.currentStep == nil)
        #expect(world.notifications.requestCount == 0)
    }

    @Test("A person who left halfway comes back to the step they left")
    func resumesWhereTheyLeft() async {
        let first = world.model()
        await first.start()
        first.advance()
        first.skip()
        #expect(first.currentStep == .permission(.notifications))

        let second = world.model()
        await second.start()
        #expect(second.currentStep == .permission(.notifications))
        #expect(second.progress.outcome(of: .welcome) == .completed)
        #expect(second.progress.outcome(of: .profile) == .skipped)
        #expect(second.visibleSteps == [
            .permission(.notifications), .permission(.contacts), .permission(.location), .finish
        ])
    }

    @Test("Starting again reads the store again, as after a background launch before the first unlock")
    func startReadsTheStoreAgain() async throws {
        let model = world.model()
        #expect(!model.isFinished)
        var progress = OnboardingProgress()
        progress.markFinished()
        world.store.save(try JSONEncoder().encode(progress), to: World.key)
        await model.start()
        #expect(model.isFinished)
        #expect(model.currentStep == nil)
    }

    @Test("Starting while a step shows keeps it, and only reads the permissions again")
    func startingAgainKeepsTheStep() async {
        let model = world.model()
        await model.start()
        model.advance()
        world.location.setStatus(.denied)
        await model.start()
        #expect(model.currentStep == .profile)
        #expect(model.permissionState(for: .location)?.status == .denied)
    }

    @Test("Starting again while the first start is reading the permissions does nothing more")
    func startingTwiceAtOnce() async {
        let gated = GatedPermissionSource(.location)
        let model = OnboardingModel(
            policy: OnboardingPolicy(steps: [.welcome, .permission(.location)]),
            permissions: [gated],
            store: world.store,
            log: world.log
        )
        gated.holdReads()
        let first = Task { await model.start() }
        await gated.waitUntilReading()
        await model.start()
        #expect(world.entries(at: .debug).contains { $0.message == "Already starting" })
        #expect(model.currentStep == nil)
        gated.releaseReads()
        await first.value
        #expect(model.currentStep == .welcome)
        #expect(world.sink.entries.count(where: { $0.message.hasPrefix("Showing step") }) == 1)
    }

    @Test("Saved progress that can't be read starts the flow over")
    func unreadableProgressStartsOver() async {
        world.store.save(Data("not json".utf8), to: World.key)
        let model = world.model()
        #expect(!model.isFinished)
        await model.start()
        #expect(model.currentStep == .welcome)
    }

    @Test("Permissions already answered elsewhere have no step")
    func answeredPermissionsArePassedOver() async {
        let world = World(contacts: .authorized, location: .restricted)
        let model = world.model()
        await model.start()
        #expect(model.visibleSteps == [.welcome, .profile, .permission(.notifications), .finish])
        model.advance()
        model.advance()
        await model.requestPermission()
        #expect(model.currentStep == .finish)
        #expect(world.contacts.requestCount == 0)
        #expect(world.location.requestCount == 0)
    }

    @Test("A flow with nothing left to show finishes as it starts")
    func nothingToShowFinishes() async {
        let world = World(notifications: .denied)
        let model = world.model(OnboardingPolicy(steps: [.permission(.notifications)]))
        await model.start()
        #expect(model.isFinished)
        #expect(model.currentStep == nil)
        #expect(world.savedProgress?.isFinished == true)
    }

    // MARK: Going on

    @Test("Continuing completes the step, saves it, and shows the next")
    func advanceCompletesAndSaves() async {
        let model = world.model()
        await model.start()
        model.advance()
        #expect(model.currentStep == .profile)
        #expect(model.canGoBack)
        #expect(model.canSkip)
        #expect(world.savedProgress?.outcome(of: .welcome) == .completed)
    }

    @Test("Continuing from the finish step finishes, and saves it")
    func finishing() async {
        let world = World(notifications: .authorized, contacts: .authorized, location: .authorized)
        let model = world.model()
        await model.start()
        model.advance()
        model.advance()
        #expect(model.currentStep == .finish)
        model.advance()
        #expect(model.isFinished)
        #expect(model.currentStep == nil)
        #expect(model.visibleSteps.isEmpty)
        #expect(!model.canGoBack)
        #expect(world.savedProgress?.isFinished == true)
        #expect(world.savedProgress?.outcome(of: .finish) == .completed)
    }

    @Test("Without a finish step, the flow finishes as the person leaves the last one")
    func finishingWithoutAFinishStep() async {
        let model = world.model(OnboardingPolicy(steps: [.welcome, .custom("theme")]))
        await model.start()
        model.advance()
        #expect(model.currentStep == .custom("theme"))
        model.advance()
        #expect(model.isFinished)
    }

    @Test("Continuing past a permission the person wasn't asked for counts as skipping it")
    func advancePastAnUnaskedPermission() async {
        let model = world.model()
        await model.start()
        model.advance()
        model.advance()
        #expect(model.currentStep == .permission(.notifications))
        model.advance()
        #expect(model.progress.outcome(of: .permission(.notifications)) == .skipped)
        #expect(world.notifications.requestCount == 0)
    }

    @Test("Actions with no step showing change nothing")
    func actionsWithoutAStep() async {
        let model = world.model()
        model.advance()
        model.skip()
        model.skipAhead()
        model.goBack()
        await model.requestPermission()
        #expect(model.currentStep == nil)
        #expect(!model.progress.hasBegun)
        #expect(world.store.load(World.key) == nil)
    }

    // MARK: Starting over

    @Test("Resetting forgets the progress, and the next start begins at the first step")
    func reset() async {
        let model = world.model(OnboardingPolicy(steps: [.welcome]))
        await model.start()
        model.advance()
        #expect(model.isFinished)
        model.reset()
        #expect(!model.isFinished)
        #expect(!model.progress.hasBegun)
        #expect(world.store.load(World.key) == nil)
        await model.start()
        #expect(model.currentStep == .welcome)
    }
}
