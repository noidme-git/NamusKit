import SwiftUI

/// The fill and label colours of a kit button, by its emphasis, tone and state, from any palette: the views read
/// them from a `Palette<Color>`, and the tests check them on a `Palette<SRGBColor>`.
enum ButtonColors {
    /// The tone a button is drawn in: danger for a destructive role, else the style's own.
    static func tone(_ tone: Tone, role: ButtonRole?) -> Tone {
        role == .destructive ? .danger : tone
    }

    /// A filled button's colours (`isProminent`), or a tinted one's. Disabled buttons are neutral.
    static func colors<Value>(
        isProminent: Bool,
        tone: Tone,
        isEnabled: Bool,
        in palette: Palette<Value>
    ) -> (fill: Value, label: Value) {
        guard isEnabled else {
            return (palette.fill, palette.secondaryText)
        }
        let colors = palette[tone]
        return isProminent ? (colors.fill, colors.onFill) : (colors.surface, colors.text)
    }

    /// The glass a button with `role` is drawn on: tinted glass turns to danger for a destructive role.
    static func glass(_ glass: GlassSurfaceStyle, role: ButtonRole?) -> GlassSurfaceStyle {
        role == .destructive && glass.tint != nil ? glass.tinted(.danger) : glass
    }

    /// The label of a button on `glass`: secondary when disabled; danger's text for a destructive role on untinted
    /// glass; otherwise left to the glass surface, which gives tinted glass its tone's content colour.
    static func glassLabel(
        _ glass: GlassSurfaceStyle,
        role: ButtonRole?,
        isEnabled: Bool,
        in palette: Palette<Color>
    ) -> AnyShapeStyle {
        if !isEnabled {
            return AnyShapeStyle(palette.secondaryText)
        }
        if role == .destructive && glass.tint == nil {
            return AnyShapeStyle(palette.danger.text)
        }
        return AnyShapeStyle(.foreground)
    }
}

/// A button's padding and type at each control size.
struct ButtonMetrics: Hashable {
    /// The space above and below the label.
    let vertical: CGFloat
    /// The space before and after the label.
    let horizontal: CGFloat
    /// The text style of the label.
    let textStyle: Font.TextStyle

    init(_ size: ControlSize) {
        switch size {
        case .mini: (vertical, horizontal, textStyle) = (Spacing.xSmall, Spacing.small, .caption)
        case .small: (vertical, horizontal, textStyle) = (6, Spacing.medium, .subheadline)
        case .regular: (vertical, horizontal, textStyle) = (10, Spacing.large, .body)
        case .large: (vertical, horizontal, textStyle) = (14, 20, .body)
        case .extraLarge: (vertical, horizontal, textStyle) = (18, Spacing.xLarge, .title3)
        @unknown default: (vertical, horizontal, textStyle) = (10, Spacing.large, .body)
        }
    }
}

/// What a pressed button does: it dims, and settles a little unless Reduce Motion is on.
enum ButtonPress {
    static let opacity = 0.75
    static let scale: CGFloat = 0.97

    static func scale(isPressed: Bool, reduceMotion: Bool) -> CGFloat {
        isPressed && !reduceMotion ? scale : 1
    }
}

/// A button filled with a solid colour: a tone's fill (prominent) or its surface (tinted).
struct SolidButtonChrome: View {
    let configuration: ButtonStyleConfiguration
    let isProminent: Bool
    let tone: Tone
    let shape: ButtonBorderShape

    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let metrics = ButtonMetrics(controlSize)
        let tone = ButtonColors.tone(tone, role: configuration.role)
        let colors = ButtonColors.colors(isProminent: isProminent, tone: tone, isEnabled: isEnabled, in: theme.palette)
        let isCircle = shape == .circle
        configuration.label
            .font(theme.typography.font(metrics.textStyle).weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(colors.label)
            .padding(.vertical, metrics.vertical)
            .padding(.horizontal, isCircle ? metrics.vertical : metrics.horizontal)
            .background(colors.fill, in: shape)
            .minimumHitArea()
            .opacity(configuration.isPressed ? ButtonPress.opacity : 1)
            .scaleEffect(ButtonPress.scale(isPressed: configuration.isPressed, reduceMotion: reduceMotion))
            .animation(Motion.quick.animation(reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

/// A button on a glass surface.
struct GlassButtonChrome: View {
    let configuration: ButtonStyleConfiguration
    let glass: GlassSurfaceStyle
    let shape: ButtonBorderShape

    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    var body: some View {
        let metrics = ButtonMetrics(controlSize)
        let glass = ButtonColors.glass(glass, role: configuration.role)
        let label = ButtonColors.glassLabel(glass, role: configuration.role, isEnabled: isEnabled, in: theme.palette)
        let isCircle = shape == .circle
        configuration.label
            .font(theme.typography.font(metrics.textStyle).weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(label)
            .padding(.vertical, metrics.vertical)
            .padding(.horizontal, isCircle ? metrics.vertical : metrics.horizontal)
            .glassSurface(glass.interactive(isEnabled), in: shape)
            .minimumHitArea()
            .opacity(configuration.isPressed ? ButtonPress.opacity : 1)
    }
}
