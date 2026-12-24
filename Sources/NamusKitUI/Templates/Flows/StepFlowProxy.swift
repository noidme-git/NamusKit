import SwiftUI

/// What a step flow's bar acts with: the step the task is on, whether it may go on, and moving on and back.
///
/// The template gives the bar one as it draws it. Going on from a step that doesn't let people go on stays on it,
/// and the template writes that they tried and shows what to fix, where the step has fields in error.
@MainActor
public struct StepFlowProxy {
    private let current: Binding<Int>
    private let blocked: Binding<Int>

    /// How many steps the task has.
    public let count: Int

    /// Whether the step lets people go on to the next: false while the app says so, or while the step has fields in
    /// error. Keep the bar's Continue enabled: a try shows what to fix.
    public let canContinue: Bool

    /// A proxy moving `step` through `count` steps, where the step lets people go on as `canContinue` says, counting
    /// in `blocked` each try to go on that it doesn't let through.
    init(step: Binding<Int>, count: Int, canContinue: Bool, blocked: Binding<Int>) {
        current = step
        self.count = count
        self.canContinue = canContinue
        self.blocked = blocked
    }

    /// The step the task is on, from 0.
    public var step: Int {
        current.wrappedValue
    }

    /// Whether the task is on its first step.
    public var isFirst: Bool {
        step <= 0
    }

    /// Whether the task is on its last step, where the bar shows the app's own last action.
    public var isLast: Bool {
        step >= count - 1
    }

    /// Goes on to the next step, where the step lets people go on; where it doesn't, stays and records that people
    /// tried, so the template shows what to fix where the step has fields in error. On the last step, does nothing:
    /// the task's end is the app's action, through ``finish(_:)``.
    public func next() {
        guard !isLast else { return }
        guard canContinue else {
            blocked.wrappedValue += 1
            return
        }
        current.wrappedValue = max(step, 0) + 1
    }

    /// Ends the task with the app's `action`, such as creating the account, where the step lets people go on. Where it
    /// doesn't, it stays and records the try, as ``next()`` does, so the template shows what to fix. Use it for the
    /// last step's own action, which ``next()`` leaves to the app.
    public func finish(_ action: @MainActor () -> Void) {
        guard canContinue else {
            blocked.wrappedValue += 1
            return
        }
        action()
    }

    /// Goes back to the step before; on the first step, does nothing.
    public func back() {
        guard !isFirst else { return }
        current.wrappedValue = min(step, count) - 1
    }
}
