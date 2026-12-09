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

/// A button's padding and type at each control size, at the theme's density.
struct ButtonMetrics: Hashable {
    /// The space around the label.
    let padding: ControlPadding
    /// The text style of the label.
    let textStyle: Font.TextStyle

    init(_ size: ControlSize, density: Theme.Density) {
        padding = density.controlPadding(size)
        textStyle = switch size {
        case .mini: .caption
        case .small: .subheadline
        case .regular, .large: .body
        case .extraLarge: .title3
        @unknown default: .body
        }
    }

    /// The space before and after the label: the vertical space on a round button, which keeps it round.
    func horizontalPadding(in shape: ButtonBorderShape) -> CGFloat {
        shape == .circle ? padding.vertical : padding.horizontal
    }
}

/// What a kit button's label gives VoiceOver and touch, whichever chrome draws it: the solid and floating buttons',
/// the icon button's, the chip toggle's and the mark button's.
enum ButtonChromeLook {
    /// Nothing VoiceOver reads of its own, so it reads the button as the system does, by its label, as a button; and
    /// taps over at least ``HitArea/minimumSize``. It's given to the label a `Button` shows, where SwiftUI looks for
    /// the area a button takes taps over.
    static let labelAccessibility = ViewAccessibility.control
}

/// What a pressed button does: it dims, and settles a little unless motion is reduced.
enum ButtonPress {
    static let opacity = 0.75
    static let scale: CGFloat = 0.97

    static func scale(isPressed: Bool, motion: Theme.MotionStyle) -> CGFloat {
        isPressed && motion.settlesPressedControls ? scale : 1
    }
}

extension View {
    /// What a pressed button does, in the theme's quick motion: it dims, and settles a little when `settles` is
    /// `true` and motion isn't reduced. Liquid Glass answers a press itself, so a button drawn on it doesn't settle.
    func pressResponse(isPressed: Bool, settles: Bool = true) -> some View {
        modifier(PressResponse(isPressed: isPressed, settles: settles))
    }
}

/// A button whose label is a mark or a symbol, such as a verification badge that explains itself or a symbol toggle:
/// no chrome of its own, taps over the minimum area, and a dimmed press.
struct MarkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .viewAccessibility(ButtonChromeLook.labelAccessibility)
            .pressResponse(isPressed: configuration.isPressed, settles: false)
    }
}

private struct PressResponse: ViewModifier {
    let isPressed: Bool
    let settles: Bool

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        content
            .opacity(isPressed ? ButtonPress.opacity : 1)
            .scaleEffect(ButtonPress.scale(isPressed: isPressed && settles, motion: theme.motion))
            .animation(theme.motion.animation(.quick), value: isPressed)
    }
}

/// A button filled with a solid colour: a tone's fill (prominent) or its surface (tinted), in the theme's button
/// shape unless the style gives one, with the theme's edge for controls.
struct SolidButtonChrome: View {
    let configuration: ButtonStyleConfiguration
    let emphasis: ButtonEmphasis
    let tone: Tone
    let shape: ButtonBorderShape?

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    var body: some View {
        let metrics = ButtonMetrics(controlSize, density: theme.density)
        let shape = shape ?? theme.corners.button
        let tone = ButtonColors.tone(tone, role: configuration.role)
        let colors = ButtonColors.colors(emphasis, tone: tone, isEnabled: isEnabled, in: theme.palette)
        configuration.label
            .font(theme.typography.font(metrics.textStyle).weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(colors.label)
            .padding(.vertical, metrics.padding.vertical)
            .padding(.horizontal, metrics.horizontalPadding(in: shape))
            .background(colors.fill ?? .clear, in: shape)
            .controlEdge(in: shape)
            .viewAccessibility(ButtonChromeLook.labelAccessibility)
            .pressResponse(isPressed: configuration.isPressed)
    }
}

/// A button on a floating surface: the surface the theme gives its backdrop's role, interactive, in the theme's button
/// shape unless the style gives one. The surface colours the label for what it draws, from the button's role and
/// state. Pressed, it dims, and settles as a solid button does unless the surface is Liquid Glass, which answers the
/// press itself.
struct FloatingButtonChrome: View {
    let configuration: ButtonStyleConfiguration
    let backdrop: FloatingButtonStyle.Backdrop
    let tint: Tone?
    let shape: ButtonBorderShape?

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize

    var body: some View {
        let metrics = ButtonMetrics(controlSize, density: theme.density)
        let shape = shape ?? theme.corners.button
        configuration.label
            .font(theme.typography.font(metrics.textStyle).weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.vertical, metrics.padding.vertical)
            .padding(.horizontal, metrics.horizontalPadding(in: shape))
            .surface(
                SurfaceRequest(
                    role: backdrop.role,
                    tint: tint,
                    isInteractive: true,
                    content: SurfaceContent(role: configuration.role, isEnabled: isEnabled)
                ),
                in: shape
            )
            .viewAccessibility(ButtonChromeLook.labelAccessibility)
            .pressResponse(isPressed: configuration.isPressed, settles: !theme.drawsGlass(for: backdrop.role))
    }
}

extension View {
    /// The theme's edge for a control drawn in solid colours, in `shape`: the palette's control outline at the
    /// theme's width for anything people act on, or none; none at all when `isShown` is `false`, as for a borderless
    /// control, which has no shape to outline.
    func controlEdge(in shape: some InsettableShape, isShown: Bool = true) -> some View {
        modifier(ControlEdgeModifier(shape: shape, isShown: isShown))
    }
}

private struct ControlEdgeModifier<Outline: InsettableShape>: ViewModifier {
    let shape: Outline
    let isShown: Bool

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale

    func body(content: Content) -> some View {
        let width = isShown ? theme.borders.interactive : .none
        content.overlay(
            shape.strokeBorder(
                width == .none ? .clear : theme.palette.outline,
                lineWidth: width.points(displayScale: displayScale)
            )
        )
    }
}
