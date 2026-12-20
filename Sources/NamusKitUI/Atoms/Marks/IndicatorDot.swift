import SwiftUI

/// A small round mark: the current page among others, something unread, someone online, a step reached.
///
/// An active dot is filled in its tone's colour; an inactive one is a ring in the palette's icon colour, so the two
/// differ by shape as well as colour, and both read on every surface. The ring is as wide as the theme's edges on
/// controls, and at least a point. A dot grows with Dynamic Type, up to twice its size.
///
/// ```swift
/// IndicatorDot(isActive: page == index)
/// IndicatorDot(tone: .success, size: .small)
/// ```
///
/// VoiceOver skips it: the view it marks says what it means, such as "Page 2 of 5" or "Online". It writes nothing to
/// the log; that view writes the change.
///
/// Don't make it the only sign of a state: put words beside it, or give the view it marks a label that says the state.
///
/// - Made of: a circle in the palette's colours, sized by its own metrics.
/// - Used by: ``PageIndicator``, ``ScaleIndicator``, ``NumberPad``'s dots, ``DecoratedAvatar``'s, ``ProfileCard``'s
///   and ``ProfileTile``'s presence, ``NotificationRow``'s, ``RequestRow``'s and ``ThreadRow``'s unread marks,
///   ``RecordingBar``'s recording mark, and an app's page indicators and status marks.
public struct IndicatorDot: View {
    /// How large a dot is, at the default text size.
    public enum Size: Sendable, Hashable, CaseIterable {
        /// 6 points: beside small text, or over an avatar's edge.
        case small
        /// 8 points: a page or an unread mark.
        case regular
        /// 12 points: a dot that needs to stand out, such as on a map.
        case large

        /// The diameter at the default text size, in points.
        var diameter: CGFloat {
            switch self {
            case .small: 6
            case .regular: 8
            case .large: 12
            }
        }
    }

    private let isActive: Bool
    private let tone: Tone
    private let size: Size

    /// Creates a dot.
    ///
    /// - Parameters:
    ///   - isActive: Whether the dot is on: filled, rather than a ring.
    ///   - tone: The colour of an active dot: the accent by default, success for someone online.
    ///   - size: How large the dot is.
    public init(isActive: Bool = true, tone: Tone = .accent, size: Size = .regular) {
        self.isActive = isActive
        self.tone = tone
        self.size = size
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale
    @TextScale(relativeTo: .caption) private var textScale

    /// The dot.
    public var body: some View {
        let diameter = IndicatorDotMetrics.diameter(size, textScale: textScale)
        let look = IndicatorDotLook(isActive: isActive, tone: tone, in: theme.palette)
        Circle()
            .fill(look.fill ?? .clear)
            .overlay(
                Circle().strokeBorder(
                    look.ring ?? .clear,
                    lineWidth: IndicatorDotMetrics.ringWidth(theme.borders).points(displayScale: displayScale)
                )
            )
            .frame(width: diameter, height: diameter)
            .viewAccessibility(Self.accessibility)
    }

    /// What VoiceOver hears of it: nothing, since the view it marks says what it means.
    nonisolated static let accessibility = ViewAccessibility.hidden
}

/// The colours of a dot, from any palette: the view reads them from a `Palette<Color>`, and the tests check them on
/// a `Palette<SRGBColor>`.
struct IndicatorDotLook<Value> {
    /// The fill of an active dot; nil for an inactive one.
    let fill: Value?
    /// The ring of an inactive dot; nil for an active one.
    let ring: Value?

    /// The colours of a dot in `tone`, active or not: the tone's text colour filling an active dot, which reads as a
    /// mark on every surface, and the palette's icon colour ringing an inactive one.
    init(isActive: Bool, tone: Tone, in palette: Palette<Value>) {
        fill = isActive ? palette[tone].text : nil
        ring = isActive ? nil : palette.icon
    }
}

/// A dot's size and the width of its ring.
enum IndicatorDotMetrics {
    /// How far a dot grows with Dynamic Type: with the text, up to twice its size.
    static let growth = DynamicTypeGrowth.twice

    /// The diameter of a dot of `size` while text is drawn at `textScale` times its default size, in whole points:
    /// it grows with larger text, up to ``growth``'s maximum, and keeps its size for smaller text.
    static func diameter(_ size: IndicatorDot.Size, textScale: CGFloat) -> CGFloat {
        growth.scaled(size.diameter, textScale: textScale)
    }

    /// The width of an inactive dot's ring: the theme's edge on controls, and at least thin.
    static func ringWidth(_ borders: Theme.Borders) -> Theme.BorderWidth {
        max(borders.interactive, .thin)
    }
}

#Preview("Indicator dot") {
    ThemesPreview {
        IndicatorDot()
        IndicatorDot(isActive: false)
        IndicatorDot(isActive: false)
        IndicatorDot(tone: .success, size: .small)
        IndicatorDot(tone: .danger, size: .large)
        IndicatorDot(isActive: false, size: .large)
    }
}
