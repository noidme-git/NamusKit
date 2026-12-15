import NamusKitCore
import SwiftUI

/// A slider for a range, such as a price, age or height range, with a thumb for each end; or, given one value, for a
/// value, such as a distance or a volume.
///
/// Each thumb runs along the theme's track, filled between the two thumbs (or from the start to the one), and snaps to
/// `step` from the lower bound; the lower thumb never passes the upper. Where the two touch, even at a bound, a drag
/// moves the one its direction points to, so they always part. Its title and its values, written by `format` in the
/// locale, show above the track, with room above and beside them for the marks Devanagari, Tamil and Telugu draw past
/// their lines. The track fills from the leading edge and a drag follows the finger, so the slider
/// mirrors in right-to-left languages. Each change of a value plays the theme's selection haptic.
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
/// person moved and how (a drag, the keyboard or VoiceOver), and at debug the quarter of the range each value settled
/// in, and a drag the system cancelled, as an alert or a scroll does; a tap or a step that moved nothing writes no
/// adjustment, and a step refused at a bound or against the other thumb is written at warning. Never the values,
/// which can be an amount, an age or a distance.
///
/// Don't use it for a few named choices, such as sizes: that's a ``ChipGroup``. Don't use it for a count people add
/// one at a time: that's a ``QuantityStepper``.
///
/// - Made of: the kit's slider thumb (one or two), its filled track, and the title and values in text roles, with
///   a ``TextMarkRoom`` above and beside them.
/// - Used by: ``FacetSection``, ``MediaControls``, and an app's filters and preferences, and its distance and volume
///   settings.
public struct RangeSlider<Format: FormatStyle & Sendable>: View
where Format.FormatInput == Double, Format.FormatOutput == String {
    private let title: Text
    private let selection: RangeSliderSelection
    private let scale: SliderScale
    private let format: Format
    /// How it behaves as a part of another control; nil for a slider of its own.
    private let part: RangeSliderPart?
    /// Whether its title shows beside its values over the track.
    private let showsTitle: Bool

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

    /// Creates a slider of `selection`, titled by `title`, its values within `bounds` on steps of `step`, written by
    /// `format`; `part` says how it behaves as a part of another control, nil for a slider of its own. With
    /// `showsTitle` false its values show over the track without its title, under a heading that already names it, as
    /// a facet's section is; VoiceOver names its thumbs by the title either way.
    init(
        title: Text,
        selection: RangeSliderSelection,
        bounds: ClosedRange<Double>,
        step: Double,
        format: Format,
        part: RangeSliderPart? = nil,
        showsTitle: Bool = true
    ) {
        self.title = title
        self.selection = selection
        scale = SliderScale(bounds: bounds, step: step)
        self.format = format
        self.part = part
        self.showsTitle = showsTitle
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.controlSize) private var controlSize
    @Environment(\.layoutDirection) private var layoutDirection
    @TextScale(relativeTo: .body) private var textScale
    @EnvironmentLog private var log
    @State private var drag: SliderDrag?
    /// Whether a drag is in progress: it turns false whenever a drag ends, also where the system cancelled it and
    /// `onEnded` never runs.
    @GestureState private var isDragging = false

    /// The slider.
    public var body: some View {
        let metrics = RangeSliderMetrics(theme.components.rangeSlider, in: theme, isPart: part != nil)
        let playsHaptic = part == nil
        let values = selection.values(in: scale)
        let side = SliderMetrics.growth.scaled(theme.sizes.controlSide(controlSize), textScale: textScale)
        VStack(alignment: .leading, spacing: metrics.spacing) {
            if metrics.showsValues {
                // Its top and sides are the slider's; the spacing under it already holds its marks.
                RangeSliderHeader(
                    title: showsTitle ? title : nil,
                    values: values,
                    format: format,
                    isRange: selection.isRange
                )
                    .textMarkRoom([.top, .horizontal])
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
                            move: { direction, source in step(thumb, direction, source: source) }
                        )
                        .padding(.leading, scale.share(of: values.value(of: thumb)) * travel)
                        .gesture(dragGesture(for: thumb, travel: travel))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: side)
        }
        .haptic(.selection, trigger: values) { _, _ in playsHaptic }
        .onChange(of: isDragging) { _, isDragging in
            // A drag the system cancelled ends without `onEnded`: it ends here, so the next one doesn't start from it.
            guard !isDragging else { return }
            endDrag(isCancelled: true)
        }
    }

    /// The drag that went down on `thumb` and moves a thumb with the finger, by the share of `travel` it's dragged:
    /// `thumb`, or, where a range's thumbs touch, the one the drag's direction picks. Settled on a step as it goes, and
    /// written to the log once it ends, or once the system cancels it.
    private func dragGesture(for thumb: RangeSliderThumb, travel: CGFloat) -> some Gesture {
        // In global space, so the drag's direction is the screen's, which the scale flips for right-to-left layouts.
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { gesture in
                let moved = SliderScale.shareMoved(by: gesture.translation.width, along: travel, in: layoutDirection)
                guard let current = selection.drag(drag, grabbed: thumb, movedBy: moved, in: scale) else { return }
                if current != drag {
                    drag = current
                }
                selection.set(current.thumb, to: scale.value(atShare: current.startShare + moved), in: scale)
            }
            .onEnded { _ in
                guard drag?.grabbed == thumb else { return }
                endDrag(isCancelled: false)
            }
    }

    /// Ends the drag in progress, if there is one, and forgets it, so the next drag starts from where its thumb is.
    private func endDrag(isCancelled: Bool) {
        guard let ended = drag else { return }
        drag = nil
        selection.end(ended, isCancelled: isCancelled, in: scale, events: RangeSliderEvents(log: log))
        part?.onSettle(selection.values(in: scale).value(of: ended.thumb))
    }

    /// Moves `thumb` a step in `direction`, asked for from `source`, and writes where it settled.
    private func step(_ thumb: RangeSliderThumb, _ direction: StepDirection, source: InputSource) {
        let steps = (direction == .increment ? 1 : -1) * (part?.stepsPerMove ?? 1)
        selection.step(thumb, by: steps, source: source, in: scale, events: RangeSliderEvents(log: log))
        part?.onSettle(selection.values(in: scale).value(of: thumb))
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
            adjustment: ViewAccessibility.Adjustment(
                increment: StepDirection.increment,
                decrement: StepDirection.decrement
            ),
            inputLabels: [name],
            minimumHitSide: HitArea.minimumSize
        )
    }

    /// "Price, minimum", "Price, maximum", or "Price" for one value.
    static func name(of thumb: RangeSliderThumb, title: Text) -> Text {
        switch thumb {
        case .lower:
            Text(
                "\(title), minimum",
                bundle: #bundle,
                comment: "VoiceOver's name for a range slider's lower thumb: the slider's title, then minimum."
            )
        case .upper:
            Text(
                "\(title), maximum",
                bundle: #bundle,
                comment: "VoiceOver's name for a range slider's upper thumb: the slider's title, then maximum."
            )
        case .value:
            title
        }
    }
}

/// A slider's title, unless a heading above names it, and its values, written by its format, above the track: read by
/// VoiceOver through the thumbs, which say the same.
private struct RangeSliderHeader<Format: FormatStyle & Sendable>: View
where Format.FormatInput == Double, Format.FormatOutput == String {
    let title: Text?
    let values: SliderValues
    let format: Format
    let isRange: Bool

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let layout = theme.sideBySideLayout(
            alignment: .firstTextBaseline,
            spacing: theme.spacing.small,
            stackedSpacing: theme.spacing.xxSmall
        )
        layout {
            if let title {
                title
                    .textRole(.label)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Group {
                if isRange {
                    Text(
                        "\(Text(values.lower, format: format)) – \(Text(values.upper, format: format))",
                        bundle: #bundle,
                        comment: "A range slider's values over its track: lower, a dash, upper: ₹1,000 – ₹5,000."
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

/// A slider's track tone, values and spacing where it's drawn: its tokens over the theme's.
struct RangeSliderMetrics: Hashable {
    /// The tone of the filled track.
    let tone: Tone
    /// Whether the title and values show above the track.
    let showsValues: Bool
    /// The space between the values and the track.
    let spacing: CGFloat

    /// The metrics of a slider with `tokens` in `theme`; a part of another control (`isPart`) never shows its title
    /// and values, which the control shows its own way.
    init(_ tokens: RangeSliderTokens, in theme: ResolvedTheme, isPart: Bool = false) {
        tone = tokens.tone ?? .accent
        showsValues = !isPart && (tokens.showsValues ?? true)
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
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
