import SwiftUI

/// A ring split into one arc per item, such as the updates a person posted, drawn around their picture: the items not
/// seen yet in the accent, the ones seen in the secondary colour.
///
/// The ring fills the square it's given, so lay it around what it marks, and its arcs run clockwise from the top in
/// the order of `seen`, in every layout direction, as a clock does. One item draws a whole ring; with more, a gap
/// separates each from the next, narrowing as the count grows so many items still read as a ring. The arcs are as
/// thick as the theme's emphasized edge (``Theme/Borders/emphasized``), and with Differentiate Without Color on, the
/// seen ones are a step thinner, so what's new shows by shape as well as colour. An empty `seen` draws nothing. Both
/// colours stand out at 3:1 or more on every surface of the palette.
///
/// ```swift
/// ZStack {
///     Avatar(person.name)
///         .padding(theme.spacing.xxSmall)
///     SegmentedRing(seen: person.updates.map(\.isSeen))
/// }
/// .accessibilityElement(children: .combine)
/// .accessibilityValue(Text("3 new updates"))
/// ```
///
/// VoiceOver skips it: say what it shows on the element it sits in, such as "3 new updates", since the ring alone
/// says it only by colour and shape. It writes nothing to the log; the view that shows the updates writes what people
/// open.
///
/// Don't use it for how far something has gone: that's a progress view with ``RingProgressViewStyle``, or a gauge
/// with ``RingGaugeStyle``.
///
/// - Made of: the kit's ring renderer, as the ring gauge and the progress ring are, in the palette's accent and
///   secondary text colours, as thick as the theme's emphasized edge.
/// - Used by: a person's picture with their updates around it, in an app's update lists and chat headers.
public struct SegmentedRing: View {
    private let seen: [Bool]

    /// Creates a ring.
    ///
    /// - Parameter seen: One flag per item, in order: whether the person has seen it.
    public init(seen: [Bool]) {
        self.seen = seen
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale

    /// The ring.
    public var body: some View {
        RingRenderer(
            track: nil,
            arcs: SegmentedRingLook.arcs(
                seen: seen,
                in: theme.palette,
                thickness: { isSeen in
                    let width = SegmentedRingLook.thickness(
                        isSeen: isSeen,
                        borders: theme.borders,
                        differentiatesWithoutColor: theme.settings.differentiatesWithoutColor
                    )
                    return .points(width.points(displayScale: displayScale))
                }
            ),
            hasRoundEnds: false
        )
        .aspectRatio(1, contentMode: .fit)
        .accessibleElement(SegmentedRingLook.element)
    }
}

/// What a segmented ring draws, from any palette: the view reads it from a `Palette<Color>`, and the tests check it on
/// a `Palette<SRGBColor>`.
enum SegmentedRingLook {
    /// The widest gap between two items, in turns: a fiftieth of the ring, about 7 degrees.
    static let maximumGap = 1.0 / 50
    /// The gap as a share of one item's arc, once items are many enough that the widest gap would crowd them.
    static let gapShare = 0.2

    /// VoiceOver skips the ring; the element it sits in says what it shows.
    static var element: AccessibleElement<Never> {
        .hidden
    }

    /// The gap between two items of `count`, in turns: none for one item, else the widest gap, or a fifth of each
    /// item's arc where that's narrower.
    static func gap(count: Int) -> Double {
        guard count > 1 else { return 0 }
        return min(maximumGap, gapShare / Double(count))
    }

    /// Where each of `count` items' arcs runs, in turns clockwise from the top: the first starts at the top, and a gap
    /// separates each from the next, half of it on each side.
    static func spans(count: Int) -> [ClosedRange<Double>] {
        guard count > 0 else { return [] }
        let share = 1 / Double(count)
        let gap = gap(count: count)
        return (0..<count).map { index in
            let start = Double(index) * share
            return (start + gap / 2)...(start + share - gap / 2)
        }
    }

    /// The colour of an item's arc: the accent's text colour while it's new, the secondary text colour once seen; both
    /// stand out on every surface.
    static func color<Value>(isSeen: Bool, in palette: Palette<Value>) -> Value {
        isSeen ? palette.secondaryText : palette.accent.text
    }

    /// How thick an item's arc is: the theme's emphasized edge, and, with Differentiate Without Color on, a step
    /// thinner once it's seen, never less than a hairline.
    static func thickness(
        isSeen: Bool,
        borders: Theme.Borders,
        differentiatesWithoutColor: Bool
    ) -> Theme.BorderWidth {
        let width = borders.emphasized
        guard isSeen, differentiatesWithoutColor else { return width }
        let widths = Theme.BorderWidth.allCases
        let index = widths.firstIndex(of: width) ?? widths.startIndex
        return max(widths[max(index - 1, widths.startIndex)], .hairline)
    }

    /// The arcs of the items `seen` says, in `palette`, each as thick as `thickness` gives for it.
    static func arcs(
        seen: [Bool],
        in palette: Palette<Color>,
        thickness: (Bool) -> RingThickness
    ) -> [RingRenderer.Arc] {
        zip(seen, spans(count: seen.count)).map { isSeen, span in
            RingRenderer.Arc(
                start: span.lowerBound,
                end: span.upperBound,
                color: color(isSeen: isSeen, in: palette),
                thickness: thickness(isSeen)
            )
        }
    }
}

#Preview("Segmented ring") {
    ThemesPreview {
        SegmentedRing(seen: [false])
            .frame(width: 56, height: 56)
        SegmentedRing(seen: [false, false, true])
            .frame(width: 56, height: 56)
        SegmentedRing(seen: [true, true, true, true, true, true, true, true, false, false, false, false])
            .frame(width: 56, height: 56)
        SegmentedRing(seen: [true, true])
            .frame(width: 56, height: 56)
            .forcingAccessibility(.differentiatesWithoutColor)
    }
}
