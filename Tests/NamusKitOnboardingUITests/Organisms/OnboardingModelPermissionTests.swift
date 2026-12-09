import Foundation
import NamusKitCore
import NamusKitUI
import Testing
@testable import NamusKitOnboardingUI

@MainActor
@Suite("Permission steps explain, ask once, and never block the person", .timeLimit(.minutes(1)))
struct OnboardingModelPermissionTests {
    /// A flow of one step and one permission step after it.
    static let shortFlow = OnboardingPolicy(steps: [.welcome, .permission(.notifications), .finish])

    /// The short flow, staying on a refused permission's step to show the way to Settings.
    static let settingsFlow = OnboardingPolicy(
        steps: [.welcome, .permission(.notifications), .finish],
        afterRefusal: .showSettings
    )

    /// A model at the notification step of `policy`.
    func modelAtNotifications(
        _ world: World,
        policy: OnboardingPolicy = shortFlow
    ) async -> OnboardingModel {
        let model = world.model(policy)
        await model.start()
        model.advance()
        #expect(model.currentStep == .permission(.notifications))
        return model
    }

    // MARK: Answers

    @Test("Allowed, the step is completed and the flow goes on")
    func allowedGoesOn() async {
        let world = World()
        let model = await modelAtNotifications(world)
        #expect(model.currentPermissionState == PermissionState(permission: .notifications, status: .notDetermined))
        await model.requestPermission()
        #expect(world.notifications.promptCount == 1)
        #expect(model.currentStep == .finish)
        #expect(model.permissionState(for: .notifications)?.status == .authorized)
        #expect(world.savedProgress?.outcome(of: .permission(.notifications)) == .completed)
        #expect(!model.isRequesting)
    }

    @Test("Allowed in part, the flow goes on too")
    func limitedGoesOn() async {
        let world = World()
        world.notifications.answer = .limited
        let model = await modelAtNotifications(world)
        await model.requestPermission()
        #expect(model.currentStep == .finish)
    }

    @Test("Refused, the flow moves on by default, and never asks again")
    func refusedMovesOn() async {
        let world = World()
        world.notifications.answer = .denied
        let model = await modelAtNotifications(world)
        await model.requestPermission()
        #expect(model.currentStep == .finish)
        #expect(model.permissionState(for: .notifications)?.action == .openSettings)
        #expect(world.savedProgress?.outcome(of: .permission(.notifications)) == .completed)

        let later = world.model(Self.shortFlow)
        later.reset()
        await later.start()
        later.advance()
        #expect(later.currentStep == .finish)
        #expect(world.notifications.requestCount == 1)
    }

    @Test("Refused, a policy that shows Settings stays on the step until the person continues")
    func refusedShowsSettings() async {
        let world = World()
        world.notifications.answer = .denied
        let model = await modelAtNotifications(world, policy: Self.settingsFlow)
        await model.requestPermission()
        #expect(model.currentStep == .permission(.notifications))
        #expect(model.currentPermissionState?.action == .openSettings)
        #expect(model.canSkip)
        await model.requestPermission()
        #expect(world.notifications.requestCount == 1)
        model.advance()
        #expect(model.currentStep == .finish)
        #expect(model.progress.outcome(of: .permission(.notifications)) == .completed)
    }

    @Test("Restricted by something else after asking, it's treated as a refusal")
    func restrictedAfterAsking() async {
        let world = World()
        world.notifications.answer = .restricted
        let model = await modelAtNotifications(world)
        await model.requestPermission()
        #expect(model.currentStep == .finish)
        #expect(model.permissionState(for: .notifications)?.action == nil)
    }

    @Test("A prompt closed without an answer leaves the step as it was, to ask again")
    func undecidedStays() async {
        let world = World()
        world.notifications.answer = .notDetermined
        let model = await modelAtNotifications(world)
        await model.requestPermission()
        #expect(model.currentStep == .permission(.notifications))
        #expect(model.currentPermissionState?.action == .request)
        #expect(model.progress.outcome(of: .permission(.notifications)) == nil)
        world.notifications.answer = .authorized
        await model.requestPermission()
        #expect(model.currentStep == .finish)
    }

    @Test("Quiet notifications are asked for in full")
    func provisionalAsksInFull() async {
        let world = World(notifications: .limited)
        let model = await modelAtNotifications(world)
        await model.requestPermission()
        #expect(world.notifications.promptCount == 1)
        #expect(model.permissionState(for: .notifications)?.status == .authorized)
        #expect(model.currentStep == .finish)
    }

    // MARK: Failures

    @Test("A prompt that couldn't show says why, keeps the step, and the next action clears it")
    func failureKeepsTheStep() async {
        let world = World()
        world.notifications.failure = PromptUnavailable()
        let model = await modelAtNotifications(world)
        await model.requestPermission()
        #expect(model.failure == .requestFailed(.notifications))
        #expect(model.currentStep == .permission(.notifications))
        #expect(!model.isRequesting)
        #expect(model.progress.outcome(of: .permission(.notifications)) == nil)
        model.skip()
        #expect(model.failure == nil)
        #expect(model.currentStep == .finish)
    }

    @Test("Asking from a step that asks for no permission does nothing")
    func requestOnAnotherStep() async {
        let world = World()
        let model = world.model(Self.shortFlow)
        await model.start()
        await model.requestPermission()
        #expect(model.currentStep == .welcome)
        #expect(world.notifications.requestCount == 0)
    }

    // MARK: While the prompt shows

    @Test("While the prompt shows, a second ask does nothing")
    func secondAskWhileAsking() async {
        let gated = GatedPermissionSource(.notifications)
        let model = OnboardingModel(policy: OnboardingPolicy(steps: [.permission(.notifications)]),
                                    permissions: [gated], store: InMemoryKeyValueStore())
        await model.start()
        let first = Task { await model.requestPermission() }
        await gated.waitUntilAsked()
        #expect(model.isRequesting)
        await model.requestPermission()
        gated.answer(.authorized)
        await first.value
        #expect(!model.isRequesting)
        #expect(model.isFinished)
    }

    @Test("While the prompt shows, the person can't leave the step, and the answer decides what's recorded")
    func leavingWhileAsking() async {
        let gated = GatedPermissionSource(.notifications)
        let model = OnboardingModel(policy: Self.shortFlow, permissions: [gated], store: InMemoryKeyValueStore())
        await model.start()
        model.advance()
        let request = Task { await model.requestPermission() }
        await gated.waitUntilAsked()
        model.advance()
        model.skip()
        model.skipAhead()
        model.goBack()
        #expect(model.currentStep == .permission(.notifications))
        #expect(model.progress.outcome(of: .permission(.notifications)) == nil)
        gated.answer(.authorized)
        await request.value
        #expect(model.currentStep == .finish)
        #expect(model.progress.outcome(of: .permission(.notifications)) == .completed)
    }

    @Test("An answer that comes after a reset updates the status but leaves the flow where it is")
    func answerAfterReset() async {
        let gated = GatedPermissionSource(.notifications)
        let model = OnboardingModel(policy: Self.shortFlow, permissions: [gated], store: InMemoryKeyValueStore())
        await model.start()
        model.advance()
        let request = Task { await model.requestPermission() }
        await gated.waitUntilAsked()
        model.reset()
        gated.answer(.denied)
        await request.value
        #expect(model.currentStep == nil)
        #expect(model.permissionState(for: .notifications)?.status == .denied)
        #expect(model.progress.outcome(of: .permission(.notifications)) == nil)
    }

    @Test("A status read that began before the prompt's answer arrived can't replace the answer")
    func staleReadLosesToTheAnswer() async {
        let world = World()
        let gated = GatedPermissionSource(.notifications)
        let model = OnboardingModel(policy: Self.shortFlow, permissions: [gated], store: world.store, log: world.log)
        await model.start()
        model.advance()
        let request = Task { await model.requestPermission() }
        await gated.waitUntilAsked()
        gated.holdReads()
        let refresh = Task { await model.refreshPermissions() }
        await gated.waitUntilReading()
        gated.answer(.authorized)
        await request.value
        #expect(model.currentStep == .finish)
        gated.releaseReads()
        await refresh.value
        #expect(model.permissionState(for: .notifications)?.status == .authorized)
        #expect(model.currentStep == .finish)
        #expect(!world.sink.entries.contains { $0.message.contains("changed from authorized") })
        model.goBack()
        #expect(model.currentStep == .permission(.notifications))
        #expect(model.currentPermissionState?.action == nil)
        #expect(model.visibleSteps == [.welcome, .permission(.notifications), .finish])
    }

    @Test("Reading the permissions while the prompt shows leaves the step to the answer")
    func refreshWhileAsking() async {
        let gated = GatedPermissionSource(.notifications)
        let model = OnboardingModel(policy: Self.shortFlow, permissions: [gated], store: InMemoryKeyValueStore())
        await model.start()
        model.advance()
        let request = Task { await model.requestPermission() }
        await gated.waitUntilAsked()
        gated.setStatus(.authorized)
        await model.refreshPermissions()
        #expect(model.currentStep == .permission(.notifications))
        #expect(model.progress.outcome(of: .permission(.notifications)) == nil)
        gated.answer(.authorized)
        await request.value
        #expect(model.currentStep == .finish)
        #expect(model.progress.outcome(of: .permission(.notifications)) == .completed)
    }

}

extension OnboardingModelPermissionTests {
    // MARK: Settings

    @Test("Turned on in Settings, the step is completed as the app comes back")
    func refreshAfterSettings() async {
        let world = World()
        world.notifications.answer = .denied
        let model = await modelAtNotifications(world, policy: Self.settingsFlow)
        await model.requestPermission()
        world.notifications.setStatus(.authorized)
        await model.refreshPermissions()
        #expect(model.currentStep == .finish)
        #expect(model.progress.outcome(of: .permission(.notifications)) == .completed)
    }

    @Test("Still off after Settings, the step stays")
    func refreshStillOff() async {
        let world = World()
        world.notifications.answer = .denied
        let model = await modelAtNotifications(world, policy: Self.settingsFlow)
        await model.requestPermission()
        await model.refreshPermissions()
        #expect(model.currentStep == .permission(.notifications))
    }

    @Test("Allowed from elsewhere before the person asks, the step goes on by itself")
    func allowedElsewhere() async {
        let world = World()
        let model = await modelAtNotifications(world)
        world.notifications.setStatus(.authorized)
        await model.refreshPermissions()
        #expect(model.currentStep == .finish)
        #expect(world.notifications.requestCount == 0)
    }

    @Test("Gone back to a permission already allowed, a refresh or a new start leaves the person there")
    func refreshKeepsAnAllowedStepGoneBackTo() async {
        let world = World()
        let model = await modelAtNotifications(world)
        await model.requestPermission()
        #expect(model.currentStep == .finish)
        model.goBack()
        #expect(model.currentStep == .permission(.notifications))
        await model.refreshPermissions()
        #expect(model.currentStep == .permission(.notifications))
        await model.start()
        #expect(model.currentStep == .permission(.notifications))
        model.advance()
        #expect(model.currentStep == .finish)
    }

    @Test("A permission changed while another step shows only changes what's ahead")
    func refreshOnAnotherStep() async {
        let world = World()
        let model = world.model(Self.shortFlow)
        await model.start()
        world.notifications.setStatus(.denied)
        await model.refreshPermissions()
        #expect(model.currentStep == .welcome)
        #expect(model.visibleSteps == [.welcome, .finish])
        model.advance()
        #expect(model.currentStep == .finish)
    }
}
