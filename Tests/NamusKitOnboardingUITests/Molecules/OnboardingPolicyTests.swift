import NamusKitUI
import Testing
@testable import NamusKitOnboardingUI

@Suite("The policy orders the flow, says what may be skipped, and where the person comes back to")
struct OnboardingPolicyTests {
    let policy = OnboardingPolicy(
        steps: [.welcome, .profile, .permission(.notifications), .custom("theme"), .permission(.location), .finish],
        optionalSteps: [.profile]
    )

    // MARK: Skipping

    @Test("Permission steps may always be skipped, even when the app lists no optional steps")
    func permissionStepsAreSkippable() {
        let strict = OnboardingPolicy(steps: [.welcome, .permission(.contacts), .finish])
        #expect(strict.isSkippable(.permission(.contacts)))
        #expect(!strict.isSkippable(.welcome))
    }

    @Test("Other steps may be skipped only when the app makes them optional; finishing, never")
    func optionalSteps() {
        #expect(policy.isSkippable(.profile))
        #expect(!policy.isSkippable(.welcome))
        #expect(!policy.isSkippable(.custom("theme")))
        #expect(!policy.isSkippable(.finish))
    }

    @Test("The permissions are the permission steps', in order")
    func permissionsInOrder() {
        #expect(policy.permissions == [.notifications, .location])
    }

    @Test("Refusals move on unless the app says otherwise")
    func defaultRefusal() {
        #expect(policy.afterRefusal == .moveOn)
        let settings = OnboardingPolicy(steps: [.permission(.location)], afterRefusal: .showSettings)
        #expect(settings.afterRefusal == .showSettings)
    }

    // MARK: Programmer errors

    #if os(macOS)
    @Test("A flow without steps stops the process")
    func emptyStepsTrap() async {
        await #expect(processExitsWith: .failure) {
            _ = OnboardingPolicy(steps: [])
        }
    }

    @Test("A step listed twice stops the process")
    func duplicateStepTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = OnboardingPolicy(steps: [.welcome, .profile, .welcome])
        }
    }

    @Test("A finish step that isn't last stops the process")
    func finishNotLastTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = OnboardingPolicy(steps: [.welcome, .finish, .profile])
        }
    }

    @Test("An optional step that isn't in the flow stops the process")
    func optionalStepOutsideTheFlowTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = OnboardingPolicy(steps: [.welcome, .finish], optionalSteps: [.profile])
        }
    }

    @Test("A finish step made optional stops the process")
    func optionalFinishTraps() async {
        await #expect(processExitsWith: .failure) {
            _ = OnboardingPolicy(steps: [.welcome, .finish], optionalSteps: [.finish])
        }
    }
    #endif

    // MARK: Resuming

    @Test("A person who hasn't begun starts at the first step")
    func startsAtTheFirstStep() {
        #expect(policy.resume(progress: OnboardingProgress(), statuses: [:]) == .init(step: .welcome))
    }

    @Test("A person comes back to the first step they neither completed nor skipped")
    func resumesAtTheFirstStepNotDone() {
        var progress = OnboardingProgress()
        progress.record(.completed, for: .welcome)
        progress.record(.skipped, for: .profile)
        let move = policy.resume(progress: progress, statuses: [.notifications: .notDetermined])
        #expect(move.step == .permission(.notifications))
    }

    @Test("A step left undone before a done one is where the person comes back to")
    func resumesAtAGapEarlierInTheFlow() {
        var progress = OnboardingProgress()
        progress.record(.completed, for: .welcome)
        progress.record(.completed, for: .permission(.notifications))
        #expect(policy.resume(progress: progress, statuses: [:]).step == .profile)
    }

    @Test("A finished flow shows nothing, even with steps a later version added")
    func finishedShowsNothing() {
        var progress = OnboardingProgress()
        progress.record(.completed, for: .welcome)
        progress.markFinished()
        #expect(policy.resume(progress: progress, statuses: [:]) == .init(step: nil))
    }

    @Test("Progress from an earlier version leads to the steps a later one added")
    func newStepsShowBeforeFinishing() {
        var progress = OnboardingProgress()
        for step in [OnboardingStep.welcome, .profile, .permission(.notifications), .permission(.location)] {
            progress.record(.completed, for: step)
        }
        #expect(policy.resume(progress: progress, statuses: [:]).step == .custom("theme"))
    }

    // MARK: Passing over permissions

    @Test(
        "A permission the system can't ask for any more is passed over",
        arguments: [PermissionStatus.authorized, .denied, .restricted]
    )
    func answeredPermissionsArePassedOver(status: PermissionStatus) {
        var progress = OnboardingProgress()
        progress.record(.completed, for: .welcome)
        progress.record(.completed, for: .profile)
        let move = policy.resume(progress: progress, statuses: [.notifications: status])
        #expect(move.step == .custom("theme"))
        #expect(move.passedOver == [.permission(.notifications)])
    }

    @Test("Quiet notifications still have their step, to ask for them in full")
    func provisionalNotificationsShow() {
        var progress = OnboardingProgress()
        progress.record(.completed, for: .welcome)
        progress.record(.completed, for: .profile)
        let move = policy.resume(progress: progress, statuses: [.notifications: .limited])
        #expect(move.step == .permission(.notifications))
    }

    @Test("Location allowed without Precise Location is passed over: only Settings changes it")
    func limitedLocationIsPassedOver() {
        var progress = OnboardingProgress()
        progress.record(.completed, for: .custom("theme"))
        let move = policy.move(
            after: .custom("theme"), progress: progress, statuses: [.location: .limited], revisited: []
        )
        #expect(move == .init(step: .finish, passedOver: [.permission(.location)]))
    }

    @Test("A permission not read yet counts as one the system can ask for")
    func unreadPermissionsShow() {
        var progress = OnboardingProgress()
        progress.record(.completed, for: .custom("theme"))
        let move = policy.move(after: .custom("theme"), progress: progress, statuses: [:], revisited: [])
        #expect(move.step == .permission(.location))
    }

    @Test("A flow whose last steps are all passed over finishes")
    func everythingPassedOverFinishes() {
        let short = OnboardingPolicy(steps: [.welcome, .permission(.notifications), .permission(.location)])
        var progress = OnboardingProgress()
        progress.record(.completed, for: .welcome)
        let move = short.move(
            after: .welcome,
            progress: progress,
            statuses: [.notifications: .denied, .location: .authorized],
            revisited: []
        )
        #expect(move == .init(step: nil, passedOver: [.permission(.notifications), .permission(.location)]))
    }

    // MARK: Going forward

    @Test("Going forward passes the steps done before this session")
    func forwardPassesDoneSteps() {
        var progress = OnboardingProgress()
        progress.record(.completed, for: .welcome)
        progress.record(.completed, for: .profile)
        let move = policy.move(after: .welcome, progress: progress, statuses: [:], revisited: [.welcome])
        #expect(move.step == .permission(.notifications))
    }

    @Test("After going back, going forward shows again the steps shown this session")
    func forwardShowsRevisitedSteps() {
        var progress = OnboardingProgress()
        progress.record(.completed, for: .welcome)
        progress.record(.completed, for: .profile)
        let move = policy.move(after: .welcome, progress: progress, statuses: [:], revisited: [.welcome, .profile])
        #expect(move.step == .profile)
    }

    @Test("A permission step shown this session shows again, even once answered")
    func revisitedPermissionShowsAgain() {
        var progress = OnboardingProgress()
        progress.record(.completed, for: .profile)
        progress.record(.completed, for: .permission(.notifications))
        let move = policy.move(
            after: .profile,
            progress: progress,
            statuses: [.notifications: .denied],
            revisited: [.profile, .permission(.notifications)]
        )
        #expect(move == .init(step: .permission(.notifications)))
    }

    @Test("Going forward from the last step finishes")
    func forwardFromTheLastStepFinishes() {
        #expect(policy.move(after: .finish, progress: OnboardingProgress(), statuses: [:], revisited: []).step == nil)
    }

    @Test("Going forward from a step the flow doesn't have finishes rather than starting over")
    func forwardFromAnUnknownStep() {
        let move = policy.move(after: .custom("gone"), progress: OnboardingProgress(), statuses: [:], revisited: [])
        #expect(move.step == nil)
    }
}
