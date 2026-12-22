import Foundation

/// The values a span stops at: every whole step from its lower bound, and its upper bound, which is always a stop, even
/// where the steps don't land on it, so the whole span can always be chosen.
///
/// The one owner of that rule: a ``FilterFacet``'s range is fitted to these stops, and a ``RangeSlider``'s thumbs
/// settle and step on them, so a span chosen on a facet's slider is a span the facet keeps. An upper bound less than a
/// millionth of a step past the last whole step is that step, so the rounding of binary fractions, as in a span of 0.9
/// in steps of 0.3, never makes two stops a hair apart.
struct SpanStops<Number: SpanNumber>: Hashable, Sendable {
    /// The lowest and highest values.
    let bounds: ClosedRange<Number>
    /// The distance between stops: a positive number, or zero for none, where every value within the bounds is a stop.
    let step: Number

    /// The stops of `bounds`, every `step` from its lower bound; a step that isn't a positive, finite number makes
    /// none.
    init(bounds: ClosedRange<Number>, step: Number?) {
        self.bounds = bounds
        self.step = if let step, step.isFinite, step > 0 { step } else { .zero }
    }

    /// The stop nearest `value`, kept within the bounds: the nearest whole step, or the upper bound where it's nearer,
    /// a tie going to the step; the lower bound for a value that isn't a number.
    func nearest(to value: Number) -> Number {
        guard !value.isNaN else { return bounds.lowerBound }
        let kept = min(max(value, bounds.lowerBound), bounds.upperBound)
        guard step > 0 else { return kept }
        let index = ((kept - bounds.lowerBound) / step).nearestWhole
        guard index < lastIndex else { return bounds.upperBound }
        let onStep = bounds.lowerBound + index * step
        return bounds.upperBound - kept < abs(kept - onStep) ? bounds.upperBound : onStep
    }

    /// The stop `count` stops on from the one nearest `value`, towards the upper bound where `count` is positive, and
    /// never past a bound: one stop down from an upper bound the steps don't land on is the last whole step. Without
    /// steps every value is a stop, so there's no next one: `value`, kept within the bounds.
    func stop(_ count: Int, from value: Number) -> Number {
        let current = nearest(to: value)
        guard step > 0, let moved = Number(exactly: count) else { return current }
        let index = current == bounds.upperBound ? lastIndex : ((current - bounds.lowerBound) / step).nearestWhole
        let target = min(max(index + moved, .zero), lastIndex)
        return target < lastIndex ? bounds.lowerBound + target * step : bounds.upperBound
    }

    /// How many stops come before the upper bound's: the whole steps in the span, and one more where the upper bound
    /// lies past the last of them.
    private var lastIndex: Number {
        let steps = ((bounds.upperBound - bounds.lowerBound) / step).nearestWhole
        let lastStep = bounds.lowerBound + steps * step
        return lastStep < bounds.upperBound - step / 1_000_000 ? steps + 1 : steps
    }
}

/// A number ``SpanStops`` counts in: `Double`, as a slider's thumbs move, or `Decimal`, as a facet keeps money exact.
protocol SpanNumber: SignedNumeric, Comparable, Hashable, Sendable {
    /// Whether it's neither infinite nor not a number.
    var isFinite: Bool { get }
    /// Whether it isn't a number.
    var isNaN: Bool { get }
    /// The whole number nearest it, a half away from zero.
    var nearestWhole: Self { get }
    /// `lhs` divided by `rhs`.
    static func / (lhs: Self, rhs: Self) -> Self
}

extension Double: SpanNumber {
    /// The whole number nearest it, a half away from zero.
    var nearestWhole: Double {
        rounded()
    }
}

extension Decimal: SpanNumber {
    /// The whole number nearest it, a half away from zero.
    var nearestWhole: Decimal {
        var exact = self
        var whole = Decimal()
        NSDecimalRound(&whole, &exact, 0, .plain)
        return whole
    }
}
