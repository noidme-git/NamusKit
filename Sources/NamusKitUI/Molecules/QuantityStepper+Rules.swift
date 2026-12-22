import SwiftUI

/// What a person asks a quantity stepper for: one more, one fewer, or to remove the line.
enum QuantityStepperAction: Hashable, Sendable {
    case increment
    case decrement
    case remove
}

/// What a quantity stepper can do at its quantity.
struct QuantityStepperState: Equatable {
    /// The quantity, kept within the range.
    let value: Int
    /// Whether a minus is possible: the quantity is above the lowest.
    let canDecrement: Bool
    /// Whether a plus is possible: the quantity is below the highest.
    let canIncrement: Bool
    /// Whether the minus is a trash can: at the lowest quantity, where the app removes the line.
    let removesOnDecrement: Bool

    /// The state at `value` within `range`, where the app removes the line or doesn't.
    init(value: Int, range: ClosedRange<Int>, canRemove: Bool) {
        self.value = min(max(value, range.lowerBound), range.upperBound)
        canDecrement = self.value > range.lowerBound
        canIncrement = self.value < range.upperBound
        removesOnDecrement = canRemove && !canDecrement
    }
}

/// What a quantity stepper keeps to: its lowest and highest quantities, how far a tap goes, whether the app is
/// updating it, and what taking the last one away does.
struct QuantityStepperRules {
    /// The lowest and highest quantities.
    let range: ClosedRange<Int>
    /// How much each tap adds or takes away: at least 1.
    let step: Int
    /// Whether the app is updating the quantity: every action waits.
    let isUpdating: Bool
    /// What taking the last one away does; nil to stop at the lowest quantity.
    let onRemove: (() -> Void)?

    /// Rules within `range`, stepping by `step`, at least 1, waiting while `isUpdating`, and removing with
    /// `onRemove`.
    init(range: ClosedRange<Int>, step: Int = 1, isUpdating: Bool = false, onRemove: (() -> Void)? = nil) {
        self.range = range
        self.step = max(step, 1)
        self.isUpdating = isUpdating
        self.onRemove = onRemove
    }

    /// Whether taking the last one away removes the line.
    var canRemove: Bool {
        onRemove != nil
    }

    /// What the stepper can do at `value`.
    func state(at value: Int) -> QuantityStepperState {
        QuantityStepperState(value: value, range: range, canRemove: canRemove)
    }

    /// Runs `action`, asked for from `source`, on `value`, writing what it did, or the refusal, to `events`: a step
    /// within the range, or `onRemove` for a remove. A step never removes the line, not even one below the lowest
    /// quantity: only ``QuantityStepperAction/remove`` does, which the trash can and VoiceOver's "Remove" action ask
    /// for by name. While the app updates the quantity, every action is refused. Returns whether it took a step.
    @discardableResult
    func perform(
        _ action: QuantityStepperAction,
        source: InputSource,
        value: Binding<Int>,
        events: QuantityStepperEvents
    ) -> Bool {
        guard !isUpdating else {
            events.refusedWhileUpdating()
            return false
        }
        let state = state(at: value.wrappedValue)
        switch action {
        case .increment:
            guard state.canIncrement else {
                events.atMaximum()
                return false
            }
            events.incremented(source: source)
            value.wrappedValue = min(state.value + step, range.upperBound)
            return true
        case .decrement:
            guard state.canDecrement else {
                events.atMinimum()
                return false
            }
            events.decremented(source: source)
            value.wrappedValue = max(state.value - step, range.lowerBound)
            return true
        case .remove:
            guard let onRemove else { return false }
            events.removeTapped(source: source)
            onRemove()
            return false
        }
    }
}
