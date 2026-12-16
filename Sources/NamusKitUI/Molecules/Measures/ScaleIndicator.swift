import SwiftUI

/// Where something sits between two ends, as a marker on a line with words under it: how a size fits ("Runs small",
/// "True to size", "Runs large"), how spicy a dish is, how firm a mattress.
///
/// The value is a share of the line, from 0 at its leading end to 1 at its trailing end, so the marker sits nearer
/// the start of the words people read first, and runs from the right in right-to-left languages. The words at the
/// ends, and the one in the middle if there is one, are the app's. At the accessibility text sizes the words stack,
/// one under the other, so none is cut. The line and its words start a little in from the indicator's sides, and the
/// words end a little above its bottom, as ``TextMarkRoom`` keeps, so the vowel signs Devanagari, Tamil and Telugu
/// draw past a line's box stay inside it.
///
/// ```swift
/// ScaleIndicator(
///     value: 0.62,
///     leading: Text("Runs small"),
///     center: Text("True to size"),
///     trailing: Text("Runs large"),
///     accessibilityValue: Text("Fit: slightly large")
/// )
/// ```
///
/// - States: the marker anywhere along the line; with words in the middle or without.
/// - Interactions: none: it shows a value people read, not one they set. For one they set, use a ``RangeSlider``
///   given one value.
///
/// VoiceOver reads it as one element, the app's spoken value, such as "Fit: slightly large", since only the app knows
/// what a position means; the line, the marker and the words under them are left out. It only draws, and writes
/// nothing to the log: the value is the app's.
///
/// Don't use it for a share of a whole, such as stock left: that's a gauge. Don't use it without words at the ends:
/// a position alone means nothing.
///
/// - Made of: a ``FilledTrack`` with nothing filled, an ``IndicatorDot`` for the marker, and the words in a text role,
///   inside a ``TextMarkRoom`` at its sides and bottom, from ``ScaleIndicatorTokens``.
/// - Used by: an app's product pages, such as how a size fits.
public struct ScaleIndicator: View {
    private let value: Double
    private let leading: Text
    private let center: Text?
    private let trailing: Text
    private let accessibilityValue: Text

    /// Creates a scale indicator.
    ///
    /// - Parameters:
    ///   - value: Where the marker sits, from 0 at the leading end to 1 at the trailing end; values outside are kept
    ///     to the ends, and one that isn't a number sits at the leading end.
    ///   - leading: The words at the leading end, such as "Runs small".
    ///   - center: The words in the middle, such as "True to size"; nil, the default, for none.
    ///   - trailing: The words at the trailing end, such as "Runs large".
    ///   - accessibilityValue: What VoiceOver reads, such as "Fit: slightly large".
    public init(
        value: Double,
        leading: Text,
        center: Text? = nil,
        trailing: Text,
        accessibilityValue: Text
    ) {
        self.value = value
        self.leading = leading
        self.center = center
        self.trailing = trailing
        self.accessibilityValue = accessibilityValue
    }

    @Environment(\.resolvedTheme) private var theme
    @TextScale(relativeTo: .caption) private var textScale

    /// The line with its marker, and the words under it.
    public var body: some View {
        let tokens = theme.components.scaleIndicator
        let diameter = IndicatorDotMetrics.diameter(tokens.resolvedMarkerSize, textScale: textScale)
        VStack(alignment: .leading, spacing: tokens.spacing(in: theme)) {
            FilledTrack(filled: 0...0)
                .frame(height: diameter)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        IndicatorDot(tone: tokens.resolvedMarkerTone, size: tokens.resolvedMarkerSize)
                            .padding(.leading, ScaleIndicatorLook.markerOffset(
                                value, width: proxy.size.width, diameter: diameter
                            ))
                    }
                }
            words(tokens: tokens)
                .textRole(tokens.resolvedLabelTextRole)
        }
        .textMarkRoom(ScaleIndicatorLook.textMarkEdges)
        .viewAccessibility(ScaleIndicatorLook.accessibility(accessibilityValue))
    }

    /// The words under the line: side by side, each at its own place, or stacked at the accessibility sizes.
    @ViewBuilder
    private func words(tokens: ScaleIndicatorTokens) -> some View {
        if theme.stacksContent {
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                leading
                center
                trailing
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xSmall) {
                leading
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
                if let center {
                    center
                        .frame(maxWidth: .infinity, alignment: .center)
                        .multilineTextAlignment(.center)
                }
                trailing
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .multilineTextAlignment(.trailing)
            }
        }
    }
}

/// Where a scale indicator's marker sits, and what VoiceOver hears of it: pure value code, which writes nothing to the
/// log.
enum ScaleIndicatorLook {
    /// The edges the indicator's words meet, where it keeps ``TextMarkRoom``: its sides, where the end words start and
    /// end, and its bottom, under the last line of words. The line is at its top.
    static let textMarkEdges: Edge.Set = [.horizontal, .bottom]

    /// What VoiceOver reads: the app's spoken value alone, as one element.
    static func accessibility(_ spokenValue: Text) -> ViewAccessibility {
        .reading(.given(spokenValue))
    }

    /// How far from the line's leading edge the marker's leading edge sits, for `value` on a line `width` wide with a
    /// marker `diameter` across: the marker stays wholly on the line at both ends.
    static func markerOffset(_ value: Double, width: CGFloat, diameter: CGFloat) -> CGFloat {
        max(width - diameter, 0) * TrackLook.share(value)
    }
}

#Preview("Scale indicator") {
    ThemesPreview {
        ScaleIndicator(
            value: 0.62,
            leading: Text(verbatim: "Runs small"),
            center: Text(verbatim: "True to size"),
            trailing: Text(verbatim: "Runs large"),
            accessibilityValue: Text(verbatim: "Fit: slightly large")
        )
        ScaleIndicator(
            value: 0.1,
            leading: Text(verbatim: "Mild"),
            trailing: Text(verbatim: "Hot"),
            accessibilityValue: Text(verbatim: "Spice: mild")
        )
    }
}
