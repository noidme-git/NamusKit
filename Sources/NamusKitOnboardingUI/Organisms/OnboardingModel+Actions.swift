import NamusKitCore
import NamusKitUI

extension OnboardingModel {
    // MARK: Going on

    /// Continues from the current step to the next, or, from ``OnboardingStep/finish`` or the last step, finishes.
    ///
    /// The step counts as completed. A permission step the person continues from without being asked, as when it
    /// shows the way to Settings, counts as completed once they've answered, and as skipped while the system could
    /// still ask. Does nothing while the system's prompt is showing: the answer decides where the flow goes.
    public func advance() {
        guard let step = currentStep else {
            log.warning("Can't continue: no step is showing")
            return
        }
        guard !isLeavingDuringPrompt("continue") else { return }
        failure = nil
        let isUnanswered = step.permission.flatMap(permissionState(for:))?.action == .request
        record(isUnanswered ? .skipped : .completed, for: step)
        log.info("Continued from step \(step: step)")
        if step == .finish {
            finishFlow()
        } else {
            moveOn(from: step)
        }
    }

    /// Skips the current step, if the policy lets the person skip it, and goes on to the next. Does nothing while the
    /// system's prompt is showing.
    public func skip() {
        guard let step = currentStep else {
            log.warning("Can't skip: no step is showing")
            return
        }
        guard !isLeavingDuringPrompt("skip") else { return }
        guard policy.isSkippable(step) else {
            log.warning("Can't skip step \(step: step): it's required")
            return
        }
        failure = nil
        record(.skipped, for: step)
        log.info("Skipped step \(step: step)")
        moveOn(from: step)
    }

    /// Skips the current step and every step after it that the person may skip, stopping at the first one they may
    /// not, such as ``OnboardingStep/finish``, or finishing when there's none: the Skip button of a flow of pages.
    ///
    /// Only steps the person hasn't done are recorded as skipped. The current step and those after it that they
    /// already completed or skipped, as after going back, keep what they did. Does nothing while the system's prompt
    /// is showing.
    public func skipAhead() {
        guard let step = currentStep else {
            log.warning("Can't skip ahead: no step is showing")
            return
        }
        guard !isLeavingDuringPrompt("skip ahead") else { return }
        guard policy.isSkippable(step) else {
            log.warning("Can't skip ahead from step \(step: step): it's required")
            return
        }
        failure = nil
        var skipped = 0
        var next: OnboardingStep? = step
        while let candidate = next, policy.isSkippable(candidate) {
            if progress.outcome(of: candidate) == nil {
                progress.record(.skipped, for: candidate)
                skipped += 1
            }
            let move = policy.move(after: candidate, progress: progress, statuses: statuses, revisited: revisited)
            notePassedOver(move.passedOver)
            next = move.step
        }
        save()
        log.info("Skipped \(skipped) steps ahead from step \(step: step)")
        if let next {
            show(next)
        } else {
            finishFlow()
        }
    }

    /// Goes back to the step this session showed before the current one, if there's one. What the person did there
    /// stays recorded until they leave it again. Does nothing while the system's prompt is showing.
    public func goBack() {
        guard currentStep != nil, !history.isEmpty else {
            log.warning("Can't go back: no earlier step this session")
            return
        }
        guard !isLeavingDuringPrompt("go back") else { return }
        let previous = history.removeLast()
        failure = nil
        currentStep = previous
        log.notice("Went back to step \(step: previous)")
    }

    /// Whether the system's prompt is showing, so the person can't leave the step yet; notes the attempt when it is.
    private func isLeavingDuringPrompt(_ action: StaticString) -> Bool {
        guard isRequesting else { return false }
        log.warning("Can't \(public: "\(action)") while the system's prompt is showing")
        return true
    }

    // MARK: Permissions

    /// Shows the system's prompt for the current step's permission, then goes on as the person answered.
    ///
    /// Call it from the permission screen's one button, after the screen has said why the app asks. When the person
    /// allows it, in full or in part, the flow goes on. When they refuse, it goes on, or stays to show the way to
    /// Settings, as the policy's ``OnboardingPolicy/afterRefusal`` says. When they close the prompt without answering,
    /// or the system can't ask, the step stays, and ``failure`` says why for a prompt that couldn't show.
    ///
    /// Does nothing when the current step asks for no permission, while a prompt is already showing, or when the
    /// system can't ask any more. While the prompt shows, the person stays on the step: ``advance()``, ``skip()``,
    /// ``skipAhead()`` and ``goBack()`` wait for the answer.
    public func requestPermission() async {
        guard let step = currentStep, let permission = step.permission, let source = sources[permission] else {
            log.warning("Can't ask for a permission: the step showing asks for none")
            return
        }
        guard !isRequesting else {
            log.debug("Already asking for permission \(permission: permission)")
            return
        }
        if let state = permissionState(for: permission), state.action != .request {
            log.warning("Not asking for permission \(permission: permission): it's \(status: state.status)")
            return
        }
        failure = nil
        isRequesting = true
        log.info("Asking for permission \(permission: permission)")
        let status: PermissionStatus
        do {
            status = try await source.request()
        } catch {
            log.error("Couldn't ask for permission \(permission: permission): \(error)")
            failure = .requestFailed(permission)
            await read(permission)
            isRequesting = false
            return
        }
        isRequesting = false
        update(permission, to: status)
        log.notice("Permission \(permission: permission) after asking: \(status: status)")
        guard currentStep == step else {
            log.debug("The step changed while asking: the flow stays where it is")
            return
        }
        answered(step, permission: permission, status: status)
    }

    /// Goes on from a permission step as the person answered.
    private func answered(_ step: OnboardingStep, permission: Permission, status: PermissionStatus) {
        let state = PermissionState(permission: permission, status: status)
        if state.allowsUse {
            record(.completed, for: step)
            moveOn(from: step)
        } else if state.action == .request {
            log.notice("Permission \(permission: permission) is still undecided: staying on its step")
        } else {
            record(.completed, for: step)
            switch policy.afterRefusal {
            case .moveOn:
                log.debug("Moving on after the refusal")
                moveOn(from: step)
            case .showSettings:
                log.notice("Showing the way to Settings for permission \(permission: permission)")
            }
        }
    }

    /// Reads every permission's status again: call it when the app comes back to the front, as after the person
    /// visited Settings.
    ///
    /// When the current step's permission went from not allowed to allowed during this read, as when the person turned
    /// it on in Settings, the flow goes on from it, as it does when they allow it from the prompt. A step whose
    /// permission was allowed already, such as one the person went back to, stays where it is.
    public func refreshPermissions() async {
        let step = currentStep
        let wasAllowed = step?.permission.flatMap(permissionState(for:))?.allowsUse ?? false
        for permission in policy.permissions {
            await read(permission)
        }
        guard !isRequesting, let step, step == currentStep, let permission = step.permission,
              permissionState(for: permission)?.allowsUse == true
        else { return }
        guard !wasAllowed else {
            log.debug("Permission \(permission: permission) was allowed already: staying on its step")
            return
        }
        log.info("Permission \(permission: permission) is allowed now: going on from its step")
        record(.completed, for: step)
        moveOn(from: step)
    }

    // MARK: Starting over

    /// Forgets the person's progress, so the flow begins at the start at the next ``start()``: for a "show the
    /// introduction again" setting, or after the app's data is wiped.
    public func reset() {
        store.remove(key)
        progress = OnboardingProgress()
        isFinished = false
        currentStep = nil
        failure = nil
        history = []
        revisited = []
        log.notice("Reset onboarding: it begins at the start")
    }
}
