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
        #expect(model.currentAsk == PermissionAsk(permission: .notifications, status: .notDetermined))
        await model.requestPermission()
        #expect(world.notifications.promptCount == 1)
        #expect(model.currentStep == .finish)
        #expect(model.ask(for: .notifications)?.status == .authorized)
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
        #expect(model.ask(for: .notifications)?.action == .openSettings)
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
        var policy = Self.shortFlow
        policy.afterRefusal = .showSettings
        let model = await modelAtNotifications(world, policy: policy)
        await model.requestPermission()
        #expect(model.currentStep == .permission(.notifications))
        #expect(model.currentAsk?.action == .openSettings)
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
        #expect(model.ask(for: .notifications)?.action == nil)
    }

    @Test("A prompt closed without an answer leaves the step as it was, to ask again")
    func undecidedStays() async {
        let world = World()
        world.notifications.answer = .notDetermined
        let model = await modelAtNotifications(world)
        await model.requestPermission()
        #expect(model.currentStep == .permission(.notifications))
        #expect(model.currentAsk?.action == .request)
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
        #expect(model.ask(for: .notifications)?.status == .authorized)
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

    @Test("An answer that comes after the person moved on updates the status but leaves the flow where it is")
    func answerAfterMovingOn() async {
        let gated = GatedPermissionSource(.notifications)
        let store = InMemoryKeyValueStore()
        let model = OnboardingModel(policy: Self.shortFlow, permissions: [gated], store: store)
        await model.start()
        model.advance()
        let request = Task { await model.requestPermission() }
        await gated.waitUntilAsked()
        model.goBack()
        #expect(model.currentStep == .welcome)
        gated.answer(.denied)
        await request.value
        #expect(model.currentStep == .welcome)
        #expect(model.ask(for: .notifications)?.status == .denied)
        #expect(model.progress.outcome(of: .permission(.notifications)) == nil)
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

    // MARK: Settings

    @Test("Turned on in Settings, the step is completed as the app comes back")
    func refreshAfterSettings() async {
        let world = World()
        world.notifications.answer = .denied
        var policy = Self.shortFlow
        policy.afterRefusal = .showSettings
        let model = await modelAtNotifications(world, policy: policy)
        await model.requestPermission()
        model.settingsOpened(for: .notifications)
        world.notifications.setStatus(.authorized)
        await model.refreshPermissions()
        #expect(model.currentStep == .finish)
        #expect(model.progress.outcome(of: .permission(.notifications)) == .completed)
    }

    @Test("Still off after Settings, the step stays")
    func refreshStillOff() async {
        let world = World()
        world.notifications.answer = .denied
        var policy = Self.shortFlow
        policy.afterRefusal = .showSettings
        let model = await modelAtNotifications(world, policy: policy)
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
