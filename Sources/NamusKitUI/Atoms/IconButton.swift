import SwiftUI

/// A round button showing only a symbol, with a name for VoiceOver and pointer tooltips.
///
/// The name is required, so the button is never silent to VoiceOver. The circle's size follows `controlSize` and
/// grows with Dynamic Type; taps count over at least ``HitArea/minimumSize`` in each direction.
///
/// ```swift
/// IconButton("Share", systemImage: "square.and.arrow.up", variant: .glass) { share() }
/// IconButton("Delete", systemImage: "trash", variant: .secondary, role: .destructive) { delete() }
/// ```
public struct IconButton: View {
    /// How an icon button is drawn.
    public struct Variant: Sendable, Hashable {
        let kind: IconButtonKind

        /// The symbol alone, in the tone's text colour.
        public static let plain = Variant(kind: .plain)
        /// The symbol on a circle of the tone's fill.
        public static let primary = Variant(kind: .primary)
        /// The symbol on a circle of the tone's quiet surface.
        public static let secondary = Variant(kind: .secondary)
        /// The symbol on a circle of regular glass.
        public static let glass = Variant(kind: .glass(.regular))

        /// The symbol on a circle of glass of `style`, such as `.clear` over a photo.
        public static func glass(_ style: GlassSurfaceStyle) -> Variant {
            Variant(kind: .glass(style))
        }
    }

    private let title: Text
    private let systemImage: String
    private let variant: Variant
    private let tone: Tone
    private let role: ButtonRole?
    private let action: () -> Void

    /// Creates an icon button named by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: The button's name, for VoiceOver and tooltips.
    ///   - systemImage: The SF Symbol to show.
    ///   - variant: How the button is drawn.
    ///   - tone: The tone it's drawn in; a destructive `role` draws it in danger.
    ///   - role: The button's role.
    ///   - action: What the button does.
    public init(
        _ titleKey: LocalizedStringKey,
        systemImage: String,
        variant: Variant = .plain,
        tone: Tone = .accent,
        role: ButtonRole? = nil,
        action: @escaping () -> Void
    ) {
        self.init(
            title: Text(titleKey), systemImage: systemImage, variant: variant, tone: tone, role: role, action: action
        )
    }

    /// Creates an icon button named by a string that isn't localized.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        systemImage: String,
        variant: Variant = .plain,
        tone: Tone = .accent,
        role: ButtonRole? = nil,
        action: @escaping () -> Void
    ) {
        self.init(
            title: Text(title), systemImage: systemImage, variant: variant, tone: tone, role: role, action: action
        )
    }

    private init(
        title: Text,
        systemImage: String,
        variant: Variant,
        tone: Tone,
        role: ButtonRole?,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.variant = variant
        self.tone = tone
        self.role = role
        self.action = action
    }

    /// The button.
    public var body: some View {
        Button(role: role, action: action) {
            Label {
                title
            } icon: {
                Image(systemName: systemImage)
            }
            .labelStyle(.iconOnly)
        }
        .buttonStyle(IconButtonStyle(variant: variant, tone: tone))
        .help(title)
    }
}

/// What an icon button's circle is drawn in.
enum IconButtonKind: Hashable {
    case plain
    case primary
    case secondary
    case glass(GlassSurfaceStyle)
}

/// The circle's diameter at each control size, before Dynamic Type.
enum IconButtonMetrics {
    static func diameter(_ size: ControlSize) -> CGFloat {
        switch size {
        case .mini: 24
        case .small: 30
        case .regular: 36
        case .large: 44
        case .extraLarge: 52
        @unknown default: 36
        }
    }

    /// How far the circle grows with Dynamic Type: with the text, up to twice its size.
    static let maximumGrowth: CGFloat = 2

    /// The symbol's size inside a circle of `diameter`.
    static func symbolSize(forDiameter diameter: CGFloat) -> CGFloat {
        (diameter * 0.45).rounded()
    }
}

private struct IconButtonStyle: ButtonStyle {
    let variant: IconButton.Variant
    let tone: Tone

    func makeBody(configuration: Configuration) -> some View {
        IconButtonChrome(configuration: configuration, variant: variant, tone: tone)
    }
}

private struct IconButtonChrome: View {
    let configuration: ButtonStyleConfiguration
    let variant: IconButton.Variant
    let tone: Tone

    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var textScale: CGFloat = 100

    var body: some View {
        let growth = min(max(textScale / 100, 1), IconButtonMetrics.maximumGrowth)
        let diameter = (IconButtonMetrics.diameter(controlSize) * growth).rounded()
        let symbol = configuration.label
            .font(.system(size: IconButtonMetrics.symbolSize(forDiameter: diameter), weight: .semibold))
            .frame(width: diameter, height: diameter)
        switch variant.kind {
        case .glass(let style):
            let glass = ButtonColors.glass(style, role: configuration.role)
            let label = ButtonColors.glassLabel(
                glass, role: configuration.role, isEnabled: isEnabled, in: theme.palette
            )
            symbol
                .foregroundStyle(label)
                .glassSurface(glass.interactive(isEnabled), in: Circle())
                .minimumHitArea()
                .opacity(configuration.isPressed ? ButtonPress.opacity : 1)
        case .plain, .primary, .secondary:
            let colors = solidColors
            let isSettling = configuration.isPressed && variant != .plain
            symbol
                .foregroundStyle(colors.label)
                .background(colors.fill, in: Circle())
                .minimumHitArea()
                .opacity(configuration.isPressed ? ButtonPress.opacity : 1)
                .scaleEffect(ButtonPress.scale(isPressed: isSettling, reduceMotion: reduceMotion))
                .animation(Motion.quick.animation(reduceMotion: reduceMotion), value: configuration.isPressed)
        }
    }

    private var solidColors: (fill: Color, label: Color) {
        let palette = theme.palette
        let tone = ButtonColors.tone(tone, role: configuration.role)
        switch variant.kind {
        case .primary:
            return ButtonColors.colors(isProminent: true, tone: tone, isEnabled: isEnabled, in: palette)
        case .secondary:
            return ButtonColors.colors(isProminent: false, tone: tone, isEnabled: isEnabled, in: palette)
        case .plain, .glass:
            return (Color.clear, isEnabled ? palette[tone].text : palette.secondaryText)
        }
    }
}
