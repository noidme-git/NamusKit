import SwiftUI

/// A line with a part of it filled, from the start to a value or between two values: the track a slider's thumb runs
/// along, a capacity gauge's bar, and the line a scale's marker sits on.
///
/// It runs the width it's given. The whole track is the palette's neutral fill, and the filled part is the tone's text
/// colour, which stands out at 3:1 or more on every surface; disabled, as `.disabled(true)` makes it, the filled part
/// takes the kit's disabled colour. Its ends are round where the theme's controls are capsules. It's 4 points thick at
/// every density, or its tokens' thickness (``FilledTrackTokens``), the one place a track's thickness is read, so
/// every component that draws one takes it; it grows thicker with Dynamic Type, up to half as thick again. The filled
/// part starts at the leading edge, so it runs from the right in right-to-left languages.
///
/// ```swift
/// FilledTrack(filled: 0...volume)
/// FilledTrack(filled: lowerBound...upperBound)
/// ```
///
/// It's a part, kept inside the kit until an app needs to build its own slider or meter: the view around it is the
/// element VoiceOver reads, so VoiceOver skips it, and it writes nothing to the log.
///
/// - Used by: ``RangeSlider``'s track, ``CapacityGaugeStyle``'s bar, ``PageIndicator``'s segments and
///   ``ScaleIndicator``'s track.
package struct FilledTrack: View {
    private let filled: ClosedRange<Double>
    private let tone: Tone

    /// Creates a track.
    ///
    /// - Parameters:
    ///   - filled: The part that's filled, as shares of the track from 0 (its leading end) to 1 (its trailing end).
    ///     Shares outside that range are kept to it.
    ///   - tone: The colour of the filled part: the accent by default.
    package init(filled: ClosedRange<Double>, tone: Tone = .accent) {
        self.filled = filled
        self.tone = tone
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @TextScale(relativeTo: .body) private var textScale

    package var body: some View {
        let thickness = TrackLook.thickness(theme.components.filledTrack, textScale: textScale)
        let shape = theme.corners.smallControl
        let span = TrackLook.span(filled)
        shape
            .fill(theme.palette.fill)
            .frame(maxWidth: .infinity)
            .frame(height: thickness)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    shape
                        .fill(TrackLook.fill(tone: tone, isEnabled: isEnabled, in: theme.palette))
                        .frame(width: proxy.size.width * (span.upperBound - span.lowerBound))
                        .padding(.leading, proxy.size.width * span.lowerBound)
                }
            }
            .viewAccessibility(TrackLook.accessibility)
    }
}

/// A track's thickness, what it fills, in which colour, and what VoiceOver hears of it, from any palette: the view
/// reads it from a `Palette<Color>`, and the tests check it on a `Palette<SRGBColor>`. A ring gauge fills its ring the
/// same way.
enum TrackLook {
    /// What VoiceOver hears of a track: nothing, since the slider or gauge around it is the element it reads.
    static let accessibility = ViewAccessibility.hidden
    /// The track's thickness at the default text size where its tokens give none: a line's weight, the same at every
    /// density.
    static let thickness: CGFloat = 4
    /// How far the track thickens with Dynamic Type: with the text, up to half as thick again.
    static let growth = DynamicTypeGrowth.halfAgain

    /// The thickness of a track with `tokens` while text is drawn at `textScale` times its default size, in whole
    /// points: the tokens' thickness, or the standard one, never below 0, grown with the text. The density doesn't
    /// change it.
    static func thickness(_ tokens: FilledTrackTokens, textScale: CGFloat) -> CGFloat {
        growth.scaled(TokenSafety.length(tokens.thickness ?? thickness), textScale: textScale)
    }

    /// `filled` kept within the whole track, 0 to 1.
    static func span(_ filled: ClosedRange<Double>) -> ClosedRange<Double> {
        let lower = share(filled.lowerBound)
        return lower...max(lower, share(filled.upperBound))
    }

    /// `value` as a share of the track, its `shownFraction`: kept within 0 to 1, so an infinite value fills the track
    /// or leaves it empty, and 0 for a value that isn't a number. (A range can't hold one in a debug build, but
    /// `ClosedRange(uncheckedBounds:)` makes one in a release build.)
    static func share(_ value: Double) -> Double {
        value.shownFraction ?? 0
    }

    /// The colour of the filled part: the tone's text colour, or the kit's disabled colour while disabled.
    static func fill<Value>(tone: Tone, isEnabled: Bool, in palette: Palette<Value>) -> Value {
        isEnabled ? palette[tone].text : SurfaceContent.disabled.text(in: palette)
    }
}

#Preview("Filled track") {
    ThemesPreview {
        VStack(spacing: 16) {
            FilledTrack(filled: 0...0.4)
            FilledTrack(filled: 0.2...0.7, tone: .success)
            FilledTrack(filled: 0...0.6).disabled(true)
        }
        .frame(width: 160)
    }
}
