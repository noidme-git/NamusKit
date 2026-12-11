import NamusKitCore
import SwiftUI

/// A slider for a range, such as a price, age or height range, with a thumb for each end; or, given one value, for a
/// value, such as a distance or a volume.
///
/// Each thumb runs along the theme's track, filled between the two thumbs (or from the start to the one), and snaps to
/// `step` from the lower bound; the lower thumb never passes the upper. Its title and its values, written by `format`
/// in the locale, show above the track. The track fills from the leading edge and a drag follows the finger, so the
/// slider mirrors in right-to-left languages. Each change of a value plays the theme's selection haptic.
///
/// ```swift
/// RangeSlider("Price", value: $priceRange, in: 0...10_000, step: 100, format: .currency(code: "INR"))
/// RangeSlider("Distance", value: $kilometres, in: 1...100, format: .number)
/// ```
///
/// VoiceOver reads each thumb as an adjustable element: "Price, minimum" and "Price, maximum", or the title alone for
/// one value, with the value in words as its value, a swipe up or down moving it a step. Voice Control answers to the
/// same names, with "increment" and "decrement". Under a keyboard each thumb takes focus, shows the theme's focus ring,
/// and moves a step with the arrow keys. The track's tone, whether the values show, and the spacing come from
/// ``RangeSliderTokens`` and the theme; the thumbs and track from the theme's controls.
///
/// It writes to the log under "ui.range-slider", once a value settles, never while it moves: at info which thumb a
/// person moved and how (a drag, the keyboard or VoiceOver), and at debug the quarter of the range each value settled in. Never the
/// values, which can be an amount, an age or a distance.
///
/// Don't use it for a few named choices, such as sizes: that's a ``ChipGroup``. Don't use it for a count people add
/// one at a time: that's a ``QuantityStepper``.
///
/// - Made of: the kit's slider thumb (one or two), its filled track, and the title and values in text roles.
/// - Used by: an app's filters and preferences, and its distance and volume settings.
public struct RangeSlider<Format: FormatStyle & Sendable>: View
where Format.FormatInput == Double, Format.FormatOutput == String {
    private let title: Text
    private let selection: RangeSliderSelection
    private let scale: SliderScale
    private let format: Format

    /// Creates a slider for a range, titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What the range is of, such as "Price".
    ///   - value: The range; each end is kept within `bounds` and on a step.
    ///   - bounds: The lowest and highest values.
    ///   - step: The distance between the values the thumbs stop at; 1 by default.
    ///   - format: How the values are written, such as `.currency(code: "INR")`.
    public init(
        _ titleKey: LocalizedStringKey,
        value: Binding<ClosedRange<Double>>,
        in bounds: ClosedRange<Double>,
        step: Double = 1,
        format: Format
    ) {
        self.init(title: Text(titleKey), selection: .range(value), bounds: bounds, step: step, format: format)
    }

    /// Creates a slider for a range, titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        value: Binding<ClosedRange<Double>>,
        in bounds: ClosedRange<Double>,
        step: Double = 1,
        format: Format
    ) {
        self.init(title: Text(titleResource), selection: .range(value), bounds: bounds, step: step, format: format)
    }

    /// Creates a slider for a range, titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        value: Binding<ClosedRange<Double>>,
        in bounds: ClosedRange<Double>,
        step: Double = 1,
        format: Format
    ) {
        self.init(title: Text(title), selection: .range(value), bounds: bounds, step: step, format: format)
    }

    /// Creates a slider for a range, titled by a `Text` you have formatted or styled.
    public init(
        _ title: Text,
        value: Binding<ClosedRange<Double>>,
        in bounds: ClosedRange<Double>,
        step: Double = 1,
        format: Format
    ) {
        self.init(title: title, selection: .range(value), bounds: bounds, step: step, format: format)
    }

    /// Creates a slider for one value, titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What the value is, such as "Distance".
    ///   - value: The value; kept within `bounds` and on a step.
    ///   - bounds: The lowest and highest values.
    ///   - step: The distance between the values the thumb stops at; 1 by default.
    ///   - format: How the value is written, such as `.number`.
    public init(
        _ titleKey: LocalizedStringKey,
        value: Binding<Double>,
        in bounds: ClosedRange<Double>,
        step: Double = 1,
        format: Format
    ) {
        self.init(title: Text(titleKey), selection: .single(value), bounds: bounds, step: step, format: format)
    }

    /// Creates a slider for one value, titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        value: Binding<Double>,
        in bounds: ClosedRange<Double>,
        step: Double = 1,
        format: Format
    ) {
        self.init(title: Text(titleResource), selection: .single(value), bounds: bounds, step: step, format: format)
    }

    /// Creates a slider for one value, titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        value: Binding<Double>,
        in bounds: ClosedRange<Double>,
        step: Double = 1,
        format: Format
    ) {
        self.init(title: Text(title), selection: .single(value), bounds: bounds, step: step, format: format)
    }

    /// Creates a slider for one value, titled by a `Text` you have formatted or styled.
    public init(
        _ title: Text,
        value: Binding<Double>,
        in bounds: ClosedRange<Double>,
        step: Double = 1,
        format: Format
    ) {
        self.init(title: title, selection: .single(value), bounds: bounds, step: step, format: format)
    }

    private init(
        title: Text,
        selection: RangeSliderSelection,
        bounds: ClosedRange<Double>,
        step: Double,
        format: Format
    ) {
        self.title = title
        self.selection = selection
        scale = SliderScale(bounds: bounds, step: step)
        self.format = format
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.controlSize) private var controlSize
    @Environment(\.layoutDirection) private var layoutDirection
    @TextScale(relativeTo: .body) private var textScale
    @EnvironmentLog private var log
    @State private var drag: SliderDrag?

    /// The slider.
    public var body: some View {
        let metrics = RangeSliderMetrics(theme.components.rangeSlider, in: theme)
        let values = selection.values(in: scale)
        let side = SliderMetrics.growth.scaled(theme.sizes.controlSide(controlSize), textScale: textScale)
        VStack(alignment: .leading, spacing: metrics.spacing) {
            if metrics.showsValues {
                RangeSliderHeader(title: title, values: values, format: format, isRange: selection.isRange)
            }
            GeometryReader { proxy in
                let travel = max(proxy.size.width - side, 1)
                ZStack(alignment: .leading) {
                    FilledTrack(filled: scale.shares(of: values), tone: metrics.tone)
                        .padding(.horizontal, side / 2)
                    ForEach(selection.thumbs, id: \.self) { thumb in
                        RangeSliderThumbView(
                            thumb: thumb,
                            isDragging: drag?.thumb == thumb,
                            accessibility: RangeSliderLook.thumbAccessibility(
                                thumb,
                                title: title,
                                value: values.value(of: thumb),
                                format: format
                            ),
                            move: { steps, source in step(thumb, by: steps, source: source) }
                        )
                        .padding(.leading, scale.share(of: values.value(of: thumb)) * travel)
                        .gesture(dragGesture(for: thumb, values: values, travel: travel))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: side)
        }
        .haptic(.selection, trigger: values)
    }

    /// The drag that moves `thumb` with the finger, by the share of `travel` it's dragged: settled on a step as it
    /// goes, and written to the log once it ends.
    private func dragGesture(for thumb: RangeSliderThumb, values: SliderValues, travel: CGFloat) -> some Gesture {
        // In global space, so the drag's direction is the screen's: flipped here for right-to-left layouts.
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { gesture in
                let start = drag?.thumb == thumb ? drag?.startShare : nil
                let startShare = start ?? scale.share(of: values.value(of: thumb))
                if start == nil {
                    drag = SliderDrag(thumb: thumb, startShare: startShare)
                }
                let direction: CGFloat = layoutDirection == .rightToLeft ? -1 : 1
                let share = startShare + Double(gesture.translation.width * direction / travel)
                selection.set(thumb, to: scale.value(atShare: share), in: scale)
            }
            .onEnded { _ in
                drag = nil
                let events = RangeSliderEvents(log: log)
                events.adjusted(thumb, source: .drag)
                events.settled(selection.values(in: scale), isRange: selection.isRange, in: scale)
            }
    }

    /// Moves `thumb` by `steps` steps, asked for from `source`, and writes where it settled.
    private func step(_ thumb: RangeSliderThumb, by steps: Int, source: InputSource) {
        RangeSliderLook.step(thumb, by: steps, source: source, selection: selection, scale: scale, events: RangeSliderEvents(log: log))
    }
}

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
            SliderValues(lower: scale.snapped(range.wrappedValue.lowerBound), upper: scale.snapped(range.wrappedValue.upperBound))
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

/// A slider's drag in progress: which thumb, and the share of the track it started at.
struct SliderDrag: Equatable {
    let thumb: RangeSliderThumb
    let startShare: Double
}

/// A slider's values along its track: kept within its bounds, on its steps, and as shares of the track.
struct SliderScale: Hashable {
    /// The lowest and highest values.
    let bounds: ClosedRange<Double>
    /// The distance between the values a thumb stops at; never below zero, and zero for no steps.
    let step: Double

    /// A scale from `bounds`, stopping every `step`; a step that isn't a positive number makes no steps.
    init(bounds: ClosedRange<Double>, step: Double) {
        self.bounds = bounds
        self.step = step.isFinite && step > 0 ? step : 0
    }

    /// `value` kept within the bounds and on the nearest step from the lower bound; the lower bound for a value that
    /// isn't a number.
    func snapped(_ value: Double) -> Double {
        guard !value.isNaN else { return bounds.lowerBound }
        let kept = min(max(value, bounds.lowerBound), bounds.upperBound)
        guard step > 0 else { return kept }
        let stepped = bounds.lowerBound + ((kept - bounds.lowerBound) / step).rounded() * step
        return min(stepped, bounds.upperBound)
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

    /// The value on a step at `share` of the track.
    func value(atShare share: Double) -> Double {
        let share = share.isNaN ? 0 : min(max(share, 0), 1)
        return snapped(bounds.lowerBound + share * (bounds.upperBound - bounds.lowerBound))
    }

    /// `value` moved by `steps` steps, kept within the bounds: a hundredth of the track at a time where there are no
    /// steps.
    func value(_ value: Double, movedBy steps: Int) -> Double {
        let distance = step > 0 ? step : (bounds.upperBound - bounds.lowerBound) / 100
        return snapped(value + Double(steps) * distance)
    }

    /// The quarter of the track `value` is in, from 1 to 4: what the log says of where a value settled, never the
    /// value.
    func band(of value: Double) -> Int {
        min(Int(share(of: value) * 4) + 1, 4)
    }
}

/// What VoiceOver hears of a slider's thumbs, and what moving one a step does.
enum RangeSliderLook {
    /// What VoiceOver hears of `thumb` at `value`: one adjustable element, named by the title and which end it is,
    /// "Price, minimum", or by the title alone for one value, with the value written by `format` as its value. Voice
    /// Control answers to the same name.
    static func thumbAccessibility<Format: FormatStyle & Sendable>(
        _ thumb: RangeSliderThumb,
        title: Text,
        value: Double,
        format: Format
    ) -> ViewAccessibility where Format.FormatInput == Double, Format.FormatOutput == String {
        let name = ViewAccessibility.Words.given(name(of: thumb, title: title))
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(name),
            value: .formatted(value, format: format),
            adjustment: ViewAccessibility.Adjustment(increment: 1, decrement: -1),
            inputLabels: [name],
            minimumHitSide: HitArea.minimumSize
        )
    }

    /// "Price, minimum", "Price, maximum", or "Price" for one value.
    static func name(of thumb: RangeSliderThumb, title: Text) -> Text {
        switch thumb {
        case .lower:
            Text("\(title), minimum", bundle: #bundle, comment: "VoiceOver's name for a range slider's lower thumb: the slider's title, then minimum.")
        case .upper:
            Text("\(title), maximum", bundle: #bundle, comment: "VoiceOver's name for a range slider's upper thumb: the slider's title, then maximum.")
        case .value:
            title
        }
    }

    /// Moves `thumb` of `selection` by `steps` steps of `scale`, asked for from `source`, and writes to `events` which
    /// thumb moved and where it settled.
    static func step(
        _ thumb: RangeSliderThumb,
        by steps: Int,
        source: InputSource,
        selection: RangeSliderSelection,
        scale: SliderScale,
        events: RangeSliderEvents
    ) {
        let values = selection.values(in: scale)
        selection.set(thumb, to: scale.value(values.value(of: thumb), movedBy: steps), in: scale)
        events.adjusted(thumb, source: source)
        events.settled(selection.values(in: scale), isRange: selection.isRange, in: scale)
    }
}

/// A slider's title and its values, written by its format, above the track: read by VoiceOver through the thumbs,
/// which say the same.
private struct RangeSliderHeader<Format: FormatStyle & Sendable>: View
where Format.FormatInput == Double, Format.FormatOutput == String {
    let title: Text
    let values: SliderValues
    let format: Format
    let isRange: Bool

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let layout = theme.sideBySideLayout(alignment: .firstTextBaseline, spacing: theme.spacing.small, stackedSpacing: theme.spacing.xxSmall)
        layout {
            title
                .textRole(.label)
                .frame(maxWidth: .infinity, alignment: .leading)
            Group {
                if isRange {
                    Text(
                        "\(Text(values.lower, format: format)) – \(Text(values.upper, format: format))",
                        bundle: #bundle,
                        comment: "A range slider's values above its track: the lower, a dash, then the upper: ₹1,000 – ₹5,000."
                    )
                } else {
                    Text(values.upper, format: format)
                }
            }
            .monospacedDigit()
            .textRole(.secondary)
        }
        .viewAccessibility(.hidden)
    }
}

/// What a thumb draws: the slider thumb, with the theme's focus ring in its shape while it has the keyboard's focus.
struct RangeSliderThumbFace: View {
    /// Whether a person is dragging it.
    let isDragging: Bool
    /// Whether it has the keyboard's focus.
    let isFocused: Bool

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        SliderThumb(isDragging: isDragging)
            .focusRing(isFocused: isFocused, in: theme.corners.squareControl)
    }
}

/// One thumb, as one adjustable element that takes the keyboard's focus and moves a step with the arrow keys.
private struct RangeSliderThumbView: View {
    let thumb: RangeSliderThumb
    let isDragging: Bool
    let accessibility: ViewAccessibility
    let move: (Int, InputSource) -> Void

    @Environment(\.layoutDirection) private var layoutDirection
    @FocusState private var isFocused: Bool

    var body: some View {
        RangeSliderThumbFace(isDragging: isDragging, isFocused: isFocused)
            .focusable()
            .focused($isFocused)
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                move(RangeSliderKeys.steps(for: press.key, layoutDirection: layoutDirection), .keyboard)
                return .handled
            }
            .viewAccessibility(accessibility) { (steps: Int) in
                move(steps, .accessibility)
            }
    }
}

/// How the arrow keys move a thumb: towards the trailing edge, or up, a step more; the other way, a step less.
enum RangeSliderKeys {
    /// The steps `key` moves a thumb in `layoutDirection`.
    static func steps(for key: KeyEquivalent, layoutDirection: LayoutDirection) -> Int {
        switch key {
        case .upArrow: 1
        case .downArrow: -1
        case .rightArrow: layoutDirection == .rightToLeft ? -1 : 1
        default: layoutDirection == .rightToLeft ? 1 : -1
        }
    }
}

/// What a slider writes to the log, under "ui.range-slider": which thumb a person moved, and where its values
/// settled, as quarters of the range; never a value.
struct RangeSliderEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.range-slider"

    /// Events written to `log`, under the slider's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person moved `thumb`, from `source`.
    func adjusted(_ thumb: RangeSliderThumb, source: InputSource) {
        log.info("adjusted thumb=\(name: thumb) source=\(name: source)")
    }

    /// The values settled at `values`: written as the quarter of `scale` each end of a range is in, or the one value
    /// is in.
    func settled(_ values: SliderValues, isRange: Bool, in scale: SliderScale) {
        if isRange {
            log.debug("settled lowerBand=\(scale.band(of: values.lower)) upperBand=\(scale.band(of: values.upper))")
        } else {
            log.debug("settled band=\(scale.band(of: values.upper))")
        }
    }
}

/// A slider's track tone, values and spacing where it's drawn: its tokens over the theme's.
struct RangeSliderMetrics: Hashable {
    /// The tone of the filled track.
    let tone: Tone
    /// Whether the title and values show above the track.
    let showsValues: Bool
    /// The space between the values and the track.
    let spacing: CGFloat

    /// The metrics of a slider with `tokens` in `theme`.
    init(_ tokens: RangeSliderTokens, in theme: ResolvedTheme) {
        tone = tokens.tone ?? .accent
        showsValues = tokens.showsValues ?? true
        spacing = TokenSafety.length(tokens.spacing.map { ($0 * theme.density.scale).rounded() } ?? theme.spacing.small)
    }
}

#Preview("Range slider") {
    @Previewable @State var price = 1_000.0...5_000.0
    @Previewable @State var distance = 25.0
    ThemesPreview {
        VStack(spacing: 16) {
            RangeSlider(String("Price"), value: $price, in: 0...10_000, step: 100, format: .currency(code: "INR"))
            RangeSlider(String("Distance"), value: $distance, in: 1...100, format: .number)
            RangeSlider(String("Age"), value: .constant(25.0...32.0), in: 18...60, format: .number)
                .disabled(true)
        }
        .frame(width: 240)
    }
}
