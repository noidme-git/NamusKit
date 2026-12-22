import SwiftUI

/// The value or range a slider moves: one binding, or a binding to a range.
enum RangeSliderSelection {
    /// A range, with a thumb at each end.
    case range(Binding<ClosedRange<Double>>)
    /// One value, with one thumb.
    case single(Binding<Double>)

    /// Whether it's a range, with two thumbs, rather than one value.
    var isRange: Bool {
        if case .range = self { true } else { false }
    }

    /// The thumbs the slider draws, in order.
    var thumbs: [RangeSliderThumb] {
        switch self {
        case .range: [.lower, .upper]
        case .single: [.value]
        }
    }

    /// The values as the slider shows them: kept within the scale, on its steps.
    func values(in scale: SliderScale) -> SliderValues {
        switch self {
        case .range(let range):
            SliderValues(
                lower: scale.snapped(range.wrappedValue.lowerBound),
                upper: scale.snapped(range.wrappedValue.upperBound)
            )
        case .single(let value):
            SliderValues(lower: scale.bounds.lowerBound, upper: scale.snapped(value.wrappedValue))
        }
    }

    /// Sets `thumb` to `value`: the lower end never above the upper, nor the upper below the lower.
    func set(_ thumb: RangeSliderThumb, to value: Double, in scale: SliderScale) {
        let values = values(in: scale)
        switch (self, thumb) {
        case (.range(let range), .lower):
            let lower = min(scale.snapped(value), values.upper)
            if lower != range.wrappedValue.lowerBound { range.wrappedValue = lower...values.upper }
        case (.range(let range), .upper), (.range(let range), .value):
            let upper = max(scale.snapped(value), values.lower)
            if upper != range.wrappedValue.upperBound { range.wrappedValue = values.lower...upper }
        case (.single(let single), _):
            let snapped = scale.snapped(value)
            if snapped != single.wrappedValue { single.wrappedValue = snapped }
        }
    }

    /// The thumb a drag that started on `grabbed` moves, once it has moved `share` along the track, towards the upper
    /// bound where positive: `grabbed` itself, unless the two thumbs of a range touch and no other finger drags one
    /// (`isAlone`). There the upper thumb, drawn last, covers the lower, so the drag's direction picks: towards the
    /// lower bound the lower thumb, the other way the upper, and nil until it has moved one way or the other. So
    /// touching thumbs, even at a bound, always part; with a finger on each, each finger moves the one it went down on.
    func thumb(
        forDragOf grabbed: RangeSliderThumb,
        movedBy share: Double,
        in scale: SliderScale,
        isAlone: Bool
    ) -> RangeSliderThumb? {
        let values = values(in: scale)
        guard isRange, isAlone, values.lower == values.upper else { return grabbed }
        if share < 0 { return .lower }
        if share > 0 { return .upper }
        return nil
    }

    /// A new drag of a finger that went down on `grabbed` and has moved `share` along the track: of the thumb
    /// ``thumb(forDragOf:movedBy:in:isAlone:)`` picks, from where that thumb is; nil until it picks one.
    func drag(grabbed: RangeSliderThumb, movedBy share: Double, in scale: SliderScale, isAlone: Bool) -> SliderDrag? {
        guard let thumb = thumb(forDragOf: grabbed, movedBy: share, in: scale, isAlone: isAlone) else { return nil }
        let start = scale.share(of: values(in: scale).value(of: thumb))
        return SliderDrag(grabbed: grabbed, thumb: thumb, startShare: start)
    }

    /// Ends `drag`, which a person let go of or, where `isCancelled`, the system took over, as it does for an alert
    /// or a scroll: the thumb stays where the drag left it, and `events` gets the cancellation, then, where the thumb
    /// moved, which one and where it settled. A tap that moved nothing writes no adjustment. The caller then forgets
    /// the drag, so the next one starts from where the thumb is. Returns whether the thumb moved.
    @discardableResult
    func end(_ drag: SliderDrag, isCancelled: Bool, in scale: SliderScale, events: RangeSliderEvents) -> Bool {
        if isCancelled {
            events.cancelled(drag.thumb)
        }
        let values = values(in: scale)
        guard scale.share(of: values.value(of: drag.thumb)) != drag.startShare else { return false }
        events.adjusted(drag.thumb, source: .drag)
        events.settled(values, isRange: isRange, in: scale)
        return true
    }

    /// Moves `thumb` by `steps` steps of `scale`, asked for from `source`, and writes to `events` which thumb moved
    /// and where it settled; or, where it can't go further that way, at a bound or against the other thumb, the step
    /// refused. Returns whether the thumb moved.
    @discardableResult
    func step(
        _ thumb: RangeSliderThumb,
        by steps: Int,
        source: InputSource,
        in scale: SliderScale,
        events: RangeSliderEvents
    ) -> Bool {
        let before = values(in: scale).value(of: thumb)
        set(thumb, to: scale.value(before, movedBy: steps), in: scale)
        let after = values(in: scale)
        guard after.value(of: thumb) != before else {
            events.stepRefused(thumb, towardsUpper: steps > 0)
            return false
        }
        events.adjusted(thumb, source: source)
        events.settled(after, isRange: isRange, in: scale)
        return true
    }
}

/// One of a slider's thumbs: the lower or upper end of a range, or a single value.
enum RangeSliderThumb: Hashable, Sendable, CaseIterable {
    case lower
    case upper
    case value
}

/// What a slider shows: the lower and upper ends of its filled track. A single value is its upper end, from the lower
/// bound.
struct SliderValues: Hashable {
    /// The lower end.
    let lower: Double
    /// The upper end.
    let upper: Double

    /// The value `thumb` is at.
    func value(of thumb: RangeSliderThumb) -> Double {
        thumb == .lower ? lower : upper
    }
}

/// A slider's drag in progress: the thumb the finger went down on, the thumb it moves, which differ only where touching
/// thumbs parted, and the share of the track the moved thumb started at.
struct SliderDrag: Equatable {
    let grabbed: RangeSliderThumb
    let thumb: RangeSliderThumb
    let startShare: Double
}

/// The drags in progress on a slider, one for each thumb a finger went down on: so two fingers on a range's two thumbs
/// each move their own, from where it was as that finger's drag began, and one lifting ends only its own drag.
struct SliderDrags: Equatable {
    /// Each drag in progress, by the thumb its finger went down on.
    private var byGrabbed: [RangeSliderThumb: SliderDrag] = [:]

    /// Creates no drags.
    init() {}

    /// Whether a drag in progress moves `thumb`, which then shows it's dragged.
    func moves(_ thumb: RangeSliderThumb) -> Bool {
        byGrabbed.values.contains { $0.thumb == thumb }
    }

    /// The drag of the finger that went down on `grabbed`, once it has moved `share` along the track: the one it
    /// began, which keeps moving the thumb it picked, even once the thumbs part; else a new one, which `selection`
    /// begins, letting the drag's direction pick between touching thumbs only while no other finger drags. Nil until
    /// it picks a thumb.
    mutating func drag(
        grabbed: RangeSliderThumb,
        movedBy share: Double,
        selection: RangeSliderSelection,
        scale: SliderScale
    ) -> SliderDrag? {
        if let current = byGrabbed[grabbed] { return current }
        let started = selection.drag(grabbed: grabbed, movedBy: share, in: scale, isAlone: byGrabbed.isEmpty)
        byGrabbed[grabbed] = started
        return started
    }

    /// Ends and forgets the drag of the finger that went down on `grabbed`, so its next drag starts from where its
    /// thumb is then; nil where that finger drags nothing, as once its drag has already ended.
    mutating func end(grabbed: RangeSliderThumb) -> SliderDrag? {
        byGrabbed.removeValue(forKey: grabbed)
    }
}

/// A slider's values along its track: kept within its bounds, on its stops, and as shares of the track.
struct SliderScale: Hashable {
    /// Where a thumb stops: every step from the lower bound, and the upper bound, even where the steps don't land on
    /// it.
    let stops: SpanStops<Double>

    /// A scale from `bounds`, stopping every `step`; a step that isn't a positive number makes no steps.
    init(bounds: ClosedRange<Double>, step: Double) {
        stops = SpanStops(bounds: bounds, step: step)
    }

    /// The lowest and highest values.
    var bounds: ClosedRange<Double> {
        stops.bounds
    }

    /// The distance between the values a thumb stops at; never below zero, and zero for no steps.
    var step: Double {
        stops.step
    }

    /// `value` kept within the bounds and on the nearest stop; the lower bound for a value that isn't a number.
    func snapped(_ value: Double) -> Double {
        stops.nearest(to: value)
    }

    /// Where `value` sits along the track, from 0 at the lower bound to 1 at the upper.
    func share(of value: Double) -> Double {
        let span = bounds.upperBound - bounds.lowerBound
        guard span > 0, span.isFinite else { return 0 }
        return min(max((value - bounds.lowerBound) / span, 0), 1)
    }

    /// The part of the track between `values`' ends, as shares.
    func shares(of values: SliderValues) -> ClosedRange<Double> {
        let lower = share(of: values.lower)
        return lower...max(lower, share(of: values.upper))
    }

    /// The value on the stop nearest `share` of the track.
    func value(atShare share: Double) -> Double {
        let share = share.isNaN ? 0 : min(max(share, 0), 1)
        return snapped(bounds.lowerBound + share * (bounds.upperBound - bounds.lowerBound))
    }

    /// `value` moved `steps` stops, never past a bound, so a step reaches the upper bound from the last whole step and
    /// back: a hundredth of the track at a time where there are no steps.
    func value(_ value: Double, movedBy steps: Int) -> Double {
        guard step > 0 else {
            return snapped(value + Double(steps) * (bounds.upperBound - bounds.lowerBound) / 100)
        }
        return stops.stop(steps, from: value)
    }

    /// How far a drag of `translation` points, along `travel` points of track, moves a thumb, as a share of the track:
    /// positive towards the upper bound. The drag is measured in the screen's direction, so in a right-to-left layout,
    /// where the upper bound is on the left, a drag to the left is positive.
    static func shareMoved(
        by translation: CGFloat,
        along travel: CGFloat,
        in layoutDirection: LayoutDirection
    ) -> Double {
        guard travel > 0, travel.isFinite else { return 0 }
        let direction: CGFloat = layoutDirection == .rightToLeft ? -1 : 1
        return Double(translation * direction / travel)
    }

    /// The quarter of the track `value` is in, from 1 to 4: what the log says of where a value settled, never the
    /// value.
    func band(of value: Double) -> Int {
        min(Int(share(of: value) * 4) + 1, 4)
    }
}
