import SwiftUI

/// The line a slider's thumb runs along, with the chosen part of it filled: from the start to a value, or between two
/// values.
///
/// It runs the width it's given. The whole track is the palette's neutral fill, and the filled part is the tone's text
/// colour, which stands out at 3:1 or more on every surface; disabled, as `.disabled(true)` makes it, the filled part
/// takes the kit's disabled colour. Its ends are round where the theme's controls are capsules, and it grows thicker
/// with Dynamic Type, up to half as thick again. The filled part starts at the leading edge, so it runs from the right
/// in right-to-left languages.
///
/// ```swift
/// SliderTrack(filled: 0...volume)
/// SliderTrack(filled: lowerBound...upperBound)
/// ```
///
/// It's a part of a slider, so VoiceOver skips it: the slider is the element VoiceOver reads and adjusts. It writes
/// nothing to the log.
public struct SliderTrack: View {
    private let filled: ClosedRange<Double>
    private let tone: Tone

    /// Creates a track.
    ///
    /// - Parameters:
    ///   - filled: The part that's filled, as shares of the track from 0 (its leading end) to 1 (its trailing end).
    ///     Shares outside that range are kept to it.
    ///   - tone: The colour of the filled part: the accent by default.
    public init(filled: ClosedRange<Double>, tone: Tone = .accent) {
        self.filled = filled
        self.tone = tone
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 100

    /// The track.
    public var body: some View {
        let thickness = SliderMetrics.growth.scaled(SliderMetrics.trackThickness, textScale: textScale / 100)
        let shape = theme.corners.smallControl
        let span = SliderTrackLook.span(filled)
        shape
            .fill(theme.palette.fill)
            .frame(maxWidth: .infinity)
            .frame(height: thickness)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    shape
                        .fill(SliderTrackLook.fill(tone: tone, isEnabled: isEnabled, in: theme.palette))
                        .frame(width: proxy.size.width * (span.upperBound - span.lowerBound))
                        .padding(.leading, proxy.size.width * span.lowerBound)
                }
            }
            .accessibilityHidden(true)
    }
}

/// What a track fills, and in which colour, from any palette: the view reads it from a `Palette<Color>`, and the tests
/// check it on a `Palette<SRGBColor>`.
enum SliderTrackLook {
    /// `filled` kept within the whole track, 0 to 1.
    static func span(_ filled: ClosedRange<Double>) -> ClosedRange<Double> {
        let lower = share(filled.lowerBound)
        return lower...max(lower, share(filled.upperBound))
    }

    /// `value` as a share of the track: its `shownFraction`, so kept within 0 to 1, and a value that isn't a number
    /// counts as 0. (A range can't hold one in a debug build, but `ClosedRange(uncheckedBounds:)` makes one in a
    /// release build.)
    static func share(_ value: Double) -> Double {
        value.shownFraction ?? 0
    }

    /// The colour of the filled part: the tone's text colour, or the kit's disabled colour while disabled.
    static func fill<Value>(tone: Tone, isEnabled: Bool, in palette: Palette<Value>) -> Value {
        isEnabled ? palette[tone].text : SurfaceContent.disabled.text(in: palette)
    }
}

#Preview("Slider track") {
    ThemesPreview {
        VStack(spacing: 16) {
            SliderTrack(filled: 0...0.4)
            SliderTrack(filled: 0.2...0.7, tone: .success)
            SliderTrack(filled: 0...0.6).disabled(true)
        }
        .frame(width: 160)
    }
}
