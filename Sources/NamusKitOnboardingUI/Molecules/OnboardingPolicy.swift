import NamusKitUI

/// The rules of an onboarding flow: its steps and their order, which steps the person may skip, where they come back
/// to when they leave halfway, and what follows a permission they refuse.
///
/// ```swift
/// let policy = OnboardingPolicy(
///     steps: [.welcome, .profile, .permission(.notifications), .permission(.location), .finish],
///     optionalSteps: [.profile]
/// )
/// ```
///
/// The rules follow Apple's guidance on onboarding and on asking for permission:
///
/// - **Never blocking.** Every permission step may be skipped, whatever ``optionalSteps`` says, and a refusal never
///   stops the flow. The app keeps working without the permission, and the feature that needs it explains again
///   when the person uses it.
/// - **Asking only what the system can still ask.** A permission step shows only while the system can show its
///   prompt (``PermissionState/Action/request``). One the person already answered, such as in an earlier session or
///   from a feature's own prompt, or one something else doesn't allow, is passed over: the system wouldn't ask again,
///   and a screen asking anyway would only be in the way.
/// - **Resuming.** A person who leaves halfway comes back to the first step they neither completed nor skipped,
///   without seeing again the ones they did.
/// - **Finishing once.** Once the person finishes, the flow doesn't show again, even when a later version adds steps.
public struct OnboardingPolicy: Sendable, Hashable {
    /// The steps, in the order they show.
    public let steps: [OnboardingStep]

    /// The steps besides the permission steps that the person may skip, such as ``OnboardingStep/profile``.
    public let optionalSteps: Set<OnboardingStep>

    /// What follows when the person refuses a permission at its step.
    public let afterRefusal: RefusalResponse

    /// Creates a policy.
    ///
    /// - Parameters:
    ///   - steps: The steps, in the order they show. A step appears once, and ``OnboardingStep/finish``, if the flow
    ///     has it, comes last; without it, the flow finishes as the person leaves the last step.
    ///   - optionalSteps: The steps besides the permission steps the person may skip, from `steps`. Permission steps
    ///     may always be skipped; ``OnboardingStep/finish`` never may.
    ///   - afterRefusal: What follows a refusal: the next step by default.
    ///
    /// - Precondition: `steps` isn't empty and has no step twice, ``OnboardingStep/finish`` is last if it's there,
    ///   and `optionalSteps` are steps of the flow other than ``OnboardingStep/finish``. A policy that breaks these
    ///   stops the app, in release builds too: build it in code, not from data that comes from elsewhere.
    public init(
        steps: [OnboardingStep],
        optionalSteps: Set<OnboardingStep> = [],
        afterRefusal: RefusalResponse = .moveOn
    ) {
        precondition(!steps.isEmpty, "An onboarding flow has at least one step")
        precondition(Set(steps).count == steps.count, "A step appears once in an onboarding flow")
        precondition(
            steps.firstIndex(of: .finish).map { $0 == steps.count - 1 } ?? true,
            "The finish step comes last"
        )
        precondition(optionalSteps.isSubset(of: steps), "Optional steps are steps of the flow")
        precondition(!optionalSteps.contains(.finish), "The finish step can't be skipped")
        self.steps = steps
        self.optionalSteps = optionalSteps
        self.afterRefusal = afterRefusal
    }

    /// The permissions the flow's steps ask for, in the order they show.
    public var permissions: [Permission] {
        steps.compactMap(\.permission)
    }

    /// Whether the person may skip `step`: a permission step always, ``OnboardingStep/finish`` never, and any other
    /// when it's one of the ``optionalSteps``.
    public func isSkippable(_ step: OnboardingStep) -> Bool {
        switch step {
        case .permission: true
        case .finish: false
        case .welcome, .profile, .custom: optionalSteps.contains(step)
        }
    }

    /// What follows when the person refuses a permission at its step.
    public enum RefusalResponse: Sendable, Hashable, CaseIterable {
        /// Go on to the next step. The step's screen doesn't come back; the feature that needs the permission
        /// explains it again, with the way to Settings, when the person uses it.
        case moveOn
        /// Stay on the step, which now shows how to turn the permission on in Settings, until the person continues.
        case showSettings
    }

    // MARK: Moving through the flow

    /// Where the flow goes next: a step to show, or nil to finish, and the permission steps passed over on the way.
    struct Move: Equatable {
        /// The step to show; nil when the flow has no step left and finishes.
        var step: OnboardingStep?
        /// The permission steps passed over because the system can't ask for their permission now.
        var passedOver: [OnboardingStep] = []
    }

    /// Where a flow with `progress` begins or resumes: the first step to show.
    ///
    /// - Parameters:
    ///   - progress: What the person did before.
    ///   - statuses: Each permission's status, as last read; one not read counts as not determined.
    func resume(progress: OnboardingProgress, statuses: [Permission: PermissionStatus]) -> Move {
        guard !progress.isFinished else { return Move(step: nil) }
        return move(from: steps.startIndex, progress: progress, statuses: statuses, revisited: [])
    }

    /// Where the flow goes on from `step`: the first step after it to show.
    ///
    /// - Parameters:
    ///   - step: The step the person leaves.
    ///   - progress: What the person did, the step they leave included.
    ///   - statuses: Each permission's status, as last read; one not read counts as not determined.
    ///   - revisited: The steps already shown in this session, which show again going forward after the person went
    ///     back, whatever they did at them.
    func move(
        after step: OnboardingStep,
        progress: OnboardingProgress,
        statuses: [Permission: PermissionStatus],
        revisited: Set<OnboardingStep>
    ) -> Move {
        guard let index = steps.firstIndex(of: step) else { return Move(step: nil) }
        return move(from: index + 1, progress: progress, statuses: statuses, revisited: revisited)
    }

    /// Whether `step` shows in the flow: one already shown this session, or one the person hasn't done whose
    /// permission, if it has one, the system can still ask for.
    func shows(
        _ step: OnboardingStep,
        progress: OnboardingProgress,
        statuses: [Permission: PermissionStatus],
        revisited: Set<OnboardingStep>
    ) -> Bool {
        if revisited.contains(step) { return true }
        guard progress.outcome(of: step) == nil, !progress.isFinished else { return false }
        return !isPassedOver(step, statuses: statuses)
    }

    /// Whether `step` asks for a permission the system can't ask for now.
    private func isPassedOver(_ step: OnboardingStep, statuses: [Permission: PermissionStatus]) -> Bool {
        guard let permission = step.permission else { return false }
        let state = PermissionState(permission: permission, status: statuses[permission] ?? .notDetermined)
        return state.action != .request
    }

    private func move(
        from start: Int,
        progress: OnboardingProgress,
        statuses: [Permission: PermissionStatus],
        revisited: Set<OnboardingStep>
    ) -> Move {
        var passedOver: [OnboardingStep] = []
        for step in steps[start...] {
            if shows(step, progress: progress, statuses: statuses, revisited: revisited) {
                return Move(step: step, passedOver: passedOver)
            }
            if progress.outcome(of: step) == nil, isPassedOver(step, statuses: statuses) {
                passedOver.append(step)
            }
        }
        return Move(step: nil, passedOver: passedOver)
    }
}
