import SwiftUI

/// The node of a step bar or a timeline: one step's place in its process, with its number or a mark for how it went.
///
/// - Upcoming: a ring in the palette's icon colour, with the step's number in secondary text.
/// - Current: filled with the accent, with the number in the colour that reads on it.
/// - Complete: filled with the accent, with a checkmark.
/// - Failed: filled with danger, with an exclamation mark.
///
/// So each status shows by its shape or its mark as well as its colour. Without a number, an upcoming marker is an
/// empty ring and a current one has a dot in it, as a timeline's nodes do. Its shape is a circle where the theme's
/// controls are capsules, and a square with the theme's small corners where they aren't; its ring is the theme's
/// emphasized edge, as wide as ``StepConnector``'s line. It's 24 points wide at every density, or its tokens' width
/// (``StepMarkerTokens``), and grows with Dynamic Type, up to twice its size.
///
/// ```swift
/// HStack {
///     ForEach(Array(steps.enumerated()), id: \.element.id) { offset, step in
///         StepMarker(status: step.status, number: offset + 1)
///     }
/// }
/// ```
///
/// VoiceOver skips it: the view that lays the steps out reads each, such as "Step 2 of 4, Address, current". It
/// writes nothing to the log; that view writes the change of step.
///
/// Don't use it for a count: that's a ``Badge``.
///
/// - Made of: a shape in the theme's small-control corners, filled or ringed in the palette's colours, with a number or
///   an ``Icon`` in the colour that reads on it.
/// - Used by: ``StepProgress``, ``StatusTimeline``, ``LiveProgressTemplate``'s small islands, and an app's step bars
///   and timelines, with ``StepConnector``.
public struct StepMarker: View {
    private let status: ProgressStep.Status
    private let number: Int?

    /// Creates a marker.
    ///
    /// - Parameters:
    ///   - status: Where the step is in its process.
    ///   - number: The step's place in its process, counting from 1, shown while the step is upcoming or current;
    ///     nil for a marker without a number, as on a timeline.
    public init(status: ProgressStep.Status, number: Int? = nil) {
        self.status = status
        self.number = number
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale
    @TextScale(relativeTo: .caption) private var textScale

    /// The marker.
    public var body: some View {
        let diameter = StepMarkerMetrics.diameter(theme.components.stepMarker, textScale: textScale)
        let look = StepMarkerLook(status: status, number: number, in: theme.palette)
        let shape = theme.corners.smallControl
        StepMarkerContent(mark: look.mark)
            .textLook(.markLabel)
            .lineLimit(1)
            .minimumScaleFactor(StepMarkerMetrics.minimumNumberScale)
            .foregroundStyle(look.content)
            .frame(width: diameter, height: diameter)
            .background(look.fill ?? .clear, in: shape)
            .overlay(
                shape.strokeBorder(
                    look.ring ?? .clear,
                    lineWidth: theme.borders.emphasized.points(displayScale: displayScale)
                )
            )
            .viewAccessibility(Self.accessibility)
    }

    /// What VoiceOver hears of it: nothing, since the view that lays the steps out reads each.
    nonisolated static let accessibility = ViewAccessibility.hidden
}

/// A step marker's size.
enum StepMarkerMetrics {
    /// The diameter at the default text size where its tokens give none: room for a two-digit number in the caption
    /// style. Like that text, it's the same at every density.
    static let diameter: CGFloat = 24
    /// How far a marker grows with Dynamic Type: with the text, up to twice its size, as indicator dots do.
    static let growth = DynamicTypeGrowth.twice
    /// How far a number shrinks to fit the marker before it's cut: to half its size, room for three digits.
    static let minimumNumberScale: CGFloat = 0.5

    /// The diameter of a marker with `tokens` while text is drawn at `textScale` times its default size, in whole
    /// points: the tokens' diameter, or the standard one, never below 0, grown with the text. The density doesn't
    /// change it.
    static func diameter(_ tokens: StepMarkerTokens, textScale: CGFloat) -> CGFloat {
        growth.scaled(TokenSafety.length(tokens.diameter ?? diameter), textScale: textScale)
    }
}

/// What a step marker shows inside its shape.
enum StepMarkerMark: Hashable {
    /// The SF Symbol of a mark that's a symbol: a dot, a checkmark or an exclamation mark; nil for a number or nothing.
    var systemImage: String? {
        switch self {
        case .dot: "circle.fill"
        case .checkmark: "checkmark"
        case .exclamationMark: "exclamationmark"
        case .number, .none: nil
        }
    }

    /// The step's number: an upcoming or current step with one.
    case number(Int)
    /// A dot: the current step without a number.
    case dot
    /// A checkmark: a complete step.
    case checkmark
    /// An exclamation mark: a failed step.
    case exclamationMark
    /// Nothing: an upcoming step without a number.
    case none
}

/// What a step marker draws, from any palette: the view reads it from a `Palette<Color>`, and the tests check it on a
/// `Palette<SRGBColor>`.
struct StepMarkerLook<Value> {
    /// The fill behind the mark; nil for an upcoming step, which is a ring.
    let fill: Value?
    /// The ring around an upcoming step; nil for the others, which are filled.
    let ring: Value?
    /// The colour of the number or symbol.
    let content: Value
    /// What shows inside.
    let mark: StepMarkerMark

    /// What a marker draws for a step in `status`, numbered `number` or not, in `palette`: a filled step's mark in the
    /// colour that reads on its fill, and an upcoming step's number in secondary text, which reads on every surface.
    init(status: ProgressStep.Status, number: Int?, in palette: Palette<Value>) {
        switch status {
        case .upcoming:
            fill = nil
            ring = palette.icon
            content = palette.secondaryText
            mark = number.map(StepMarkerMark.number) ?? .none
        case .current:
            fill = palette.accent.fill
            ring = nil
            content = palette.accent.onFill
            mark = number.map(StepMarkerMark.number) ?? .dot
        case .complete:
            fill = palette.accent.fill
            ring = nil
            content = palette.accent.onFill
            mark = .checkmark
        case .failed:
            fill = palette.danger.fill
            ring = nil
            content = palette.danger.onFill
            mark = .exclamationMark
        }
    }
}

/// The number or symbol inside a marker.
private struct StepMarkerContent: View {
    let mark: StepMarkerMark

    var body: some View {
        if case .number(let number) = mark {
            Text(number, format: .number)
        } else if let symbol = mark.systemImage {
            Icon(systemImage: symbol, coloring: .inherited)
                .imageScale(mark == .dot ? .small : .medium)
        }
    }
}

#Preview("Step marker") {
    ThemesPreview {
        StepMarker(status: .complete, number: 1)
        StepMarker(status: .current, number: 2)
        StepMarker(status: .upcoming, number: 3)
        StepMarker(status: .failed, number: 4)
        StepMarker(status: .current)
        StepMarker(status: .upcoming)
    }
}
