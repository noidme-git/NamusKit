import SwiftUI

/// How strongly a button drawn in solid colours shows its tone.
enum ButtonEmphasis: Hashable, Sendable, CaseIterable {
    /// On the tone's fill: a primary button.
    case prominent
    /// On the tone's quiet surface: a secondary button.
    case tinted
    /// No fill: the label alone, in the tone's text colour, as a borderless button draws it.
    case borderless
}

/// The fill and label colours of a kit button, by its emphasis, tone and state, from any palette: the views read
/// them from a `Palette<Color>`, and the tests check them on a `Palette<SRGBColor>`.
enum ButtonColors {
    /// The tone a button is drawn in: danger for a destructive role, else the style's own.
    static func tone(_ tone: Tone, role: ButtonRole?) -> Tone {
        role == .destructive ? .danger : tone
    }

    /// A button's fill (`nil` for a borderless one) and label. Every label reads on its fill, and a borderless one on
    /// every surface. Disabled buttons are neutral.
    static func colors<Value>(
        _ emphasis: ButtonEmphasis,
        tone: Tone,
        isEnabled: Bool,
        in palette: Palette<Value>
    ) -> (fill: Value?, label: Value) {
        guard isEnabled else {
            return (emphasis == .borderless ? nil : palette.fill, palette.secondaryText)
        }
        let colors = palette[tone]
        switch emphasis {
        case .prominent: return (colors.fill, colors.onFill)
        case .tinted: return (colors.surface, colors.text)
        case .borderless: return (nil, colors.text)
        }
    }
}

extension GlassContentKind {
    /// What a button's label is to the glass it sits on: disabled whatever its role, else destructive or standard.
    init(role: ButtonRole?, isEnabled: Bool) {
        if !isEnabled {
            self = .disabled
        } else if role == .destructive {
            self = .destructive
        } else {
            self = .standard
        }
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
    let emphasis: ButtonEmphasis
    let tone: Tone
    let shape: ButtonBorderShape

    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let metrics = ButtonMetrics(controlSize)
        let tone = ButtonColors.tone(tone, role: configuration.role)
        let colors = ButtonColors.colors(emphasis, tone: tone, isEnabled: isEnabled, in: theme.palette)
        let isCircle = shape == .circle
        configuration.label
            .font(theme.typography.font(metrics.textStyle).weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(colors.label)
            .padding(.vertical, metrics.vertical)
            .padding(.horizontal, isCircle ? metrics.vertical : metrics.horizontal)
            .background(colors.fill ?? .clear, in: shape)
            .minimumHitArea()
            .opacity(configuration.isPressed ? ButtonPress.opacity : 1)
            .scaleEffect(ButtonPress.scale(isPressed: configuration.isPressed, reduceMotion: reduceMotion))
            .animation(Motion.quick.animation(reduceMotion: reduceMotion), value: configuration.isPressed)
    }
}

/// A button on a glass surface. The surface colours the label for what it draws, from the button's role and state.
struct GlassButtonChrome: View {
    let configuration: ButtonStyleConfiguration
    let glass: GlassSurface
    let shape: ButtonBorderShape

    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    var body: some View {
        let metrics = ButtonMetrics(controlSize)
        let label = GlassContentKind(role: configuration.role, isEnabled: isEnabled)
        let isCircle = shape == .circle
        configuration.label
            .font(theme.typography.font(metrics.textStyle).weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.vertical, metrics.vertical)
            .padding(.horizontal, isCircle ? metrics.vertical : metrics.horizontal)
            .glassSurface(glass.interactive(), in: shape, carrying: label)
            .minimumHitArea()
            .opacity(configuration.isPressed ? ButtonPress.opacity : 1)
    }
}
