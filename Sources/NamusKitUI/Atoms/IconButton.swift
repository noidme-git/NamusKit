import NamusKitCore
import SwiftUI

/// A button showing only a symbol, with a name for VoiceOver and pointer tooltips.
///
/// The name is required, so the button is never silent to VoiceOver, which reads it as a button, and Voice Control
/// answers to it. It's as tall as it's wide: a circle where the theme's controls are capsules, else a square with the
/// theme's medium corners, as its buttons have. Its size follows `controlSize` and the theme's density, and grows with
/// Dynamic Type; taps count over at least ``HitArea/minimumSize`` in each direction. Its styles use the words of
/// SwiftUI's and the kit's button styles, and a destructive role draws any of them in danger, as those styles do.
///
/// ```swift
/// IconButton("Share", systemImage: "square.and.arrow.up", style: .floating) { share() }
/// IconButton("Close", systemImage: "xmark", style: .floating(over: .media)) { close() }
/// IconButton("Delete", systemImage: "trash", style: .secondary, role: .destructive) { delete() }
/// IconButton("Favourite", systemImage: "star.fill", style: .borderless(.warning)) { favourite() }
/// ```
///
/// Like the system's buttons, it plays no haptic of its own: mark what its action did with `haptic(_:trigger:)`.
///
/// Each tap is written to the log at info, under "ui.icon-button", with the button's style and role: never its name
/// or its symbol, which the app chose.
///
/// Don't use it for an action that needs words to be understood, such as "Place order": give that a button with a
/// title.
///
/// - Made of: a `Button` labelled by its name and an ``Icon`` of its symbol, in the style's surface or colours from the
///   theme.
/// - Used by: ``Banner``'s close button, and an app's toolbars, cards and media.
public struct IconButton: View {
    /// How an icon button is drawn: ``borderless``, as SwiftUI's borderless buttons are, or ``primary``,
    /// ``secondary`` or ``floating``, as the kit's button styles are; in the accent or in another tone.
    public struct Style: Sendable, Hashable {
        /// What draws the button.
        let kind: IconButtonKind

        /// The symbol alone, in the accent's text colour, as a borderless button draws its label.
        public static let borderless = Style(kind: .solid(.borderless, .accent))

        /// The symbol alone, in `tone`'s text colour.
        public static func borderless(_ tone: Tone) -> Style {
            Style(kind: .solid(.borderless, tone))
        }

        /// The symbol on the accent's fill, as ``PrimaryButtonStyle`` draws a button.
        public static let primary = Style(kind: .solid(.prominent, .accent))

        /// The symbol on `tone`'s fill.
        public static func primary(_ tone: Tone) -> Style {
            Style(kind: .solid(.prominent, tone))
        }

        /// The symbol on the accent's quiet surface, as ``SecondaryButtonStyle`` draws a button.
        public static let secondary = Style(kind: .solid(.tinted, .accent))

        /// The symbol on `tone`'s quiet surface.
        public static func secondary(_ tone: Tone) -> Style {
            Style(kind: .solid(.tinted, tone))
        }

        /// The symbol on the theme's floating surface, as ``FloatingButtonStyle`` draws a button.
        public static let floating = Style(kind: .floating(.content, tint: nil))

        /// The symbol on the theme's surface for controls over `backdrop`, tinted with `tint` if one is given, such as
        /// `.floating(over: .media)` over a photo.
        public static func floating(
            over backdrop: FloatingButtonStyle.Backdrop = .content,
            tint: Tone? = nil
        ) -> Style {
            Style(kind: .floating(backdrop, tint: tint))
        }
    }

    private let title: Text
    private let systemImage: String
    private let style: Style
    private let role: ButtonRole?
    private let action: () -> Void

    /// Creates an icon button named by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: The button's name, for VoiceOver and tooltips.
    ///   - systemImage: The SF Symbol to show.
    ///   - style: How the button is drawn.
    ///   - role: The button's role; a destructive role draws any style in danger.
    ///   - action: What the button does.
    public init(
        _ titleKey: LocalizedStringKey,
        systemImage: String,
        style: Style = .borderless,
        role: ButtonRole? = nil,
        action: @escaping () -> Void
    ) {
        self.init(title: Text(titleKey), systemImage: systemImage, style: style, role: role, action: action)
    }

    /// Creates an icon button named by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        systemImage: String,
        style: Style = .borderless,
        role: ButtonRole? = nil,
        action: @escaping () -> Void
    ) {
        self.init(title: Text(titleResource), systemImage: systemImage, style: style, role: role, action: action)
    }

    /// Creates an icon button named by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        systemImage: String,
        style: Style = .borderless,
        role: ButtonRole? = nil,
        action: @escaping () -> Void
    ) {
        self.init(title: Text(title), systemImage: systemImage, style: style, role: role, action: action)
    }

    /// Creates an icon button named by a `Text`, such as a formatted one or one from the kit's own strings.
    ///
    /// - Parameters:
    ///   - title: The button's name, for VoiceOver and tooltips.
    ///   - systemImage: The SF Symbol to show.
    ///   - style: How the button is drawn.
    ///   - role: The button's role; a destructive role draws any style in danger.
    ///   - action: What the button does.
    public init(
        _ title: Text,
        systemImage: String,
        style: Style = .borderless,
        role: ButtonRole? = nil,
        action: @escaping () -> Void
    ) {
        self.init(title: title, systemImage: systemImage, style: style, role: role, action: action)
    }

    private init(
        title: Text,
        systemImage: String,
        style: Style,
        role: ButtonRole?,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.style = style
        self.role = role
        self.action = action
    }

    @EnvironmentLog private var log

    /// The button.
    public var body: some View {
        Button(role: role) {
            tap(log: log)
        } label: {
            Label {
                title
            } icon: {
                Icon(systemImage: systemImage, coloring: .inherited)
            }
            .labelStyle(.iconOnly)
        }
        .buttonStyle(IconButtonChromeStyle(style: style))
        .viewAccessibility(accessibility)
        .help(title)
    }

    /// What VoiceOver hears of the button: its name, as a button, the system's trait. Voice Control answers to the same
    /// name, which pointer tooltips show, since the symbol has no words of its own.
    var accessibility: ViewAccessibility {
        ViewAccessibility(label: .words(.given(title)))
    }

    /// What a tap does: writes it to `log`, then runs the action.
    func tap(log: Log) {
        IconButtonEvents(log: log).tapped(style: style, role: role)
        action()
    }
}

/// What an icon button writes to the log, under "ui.icon-button": a tap, through ``IconButton/tap(log:)``.
struct IconButtonEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.icon-button"

    /// Events written to `log`, under the icon button's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the button.
    func tapped(style: IconButton.Style, role: ButtonRole?) {
        log.info("tapped style=\(public: style.kind.name) role=\(public: Self.name(of: role))")
    }

    /// The role's name: "none" without one.
    static func name(of role: ButtonRole?) -> String {
        guard let role else { return "none" }
        return switch role {
        case .destructive: "destructive"
        case .cancel: "cancel"
        case .confirm: "confirm"
        case .close: "close"
        default: "other"
        }
    }
}

/// What draws an icon button.
enum IconButtonKind: Sendable, Hashable {
    /// The symbol in a tone, on its fill or quiet surface, or alone for borderless emphasis.
    case solid(ButtonEmphasis, Tone)
    /// The symbol on a floating surface, over a backdrop, tinted or not.
    case floating(FloatingButtonStyle.Backdrop, tint: Tone?)

    /// The style's name, as the button's styles are called: "primary", "floatingOverMedia" and so on.
    var name: String {
        switch self {
        case .solid(.prominent, _): "primary"
        case .solid(.tinted, _): "secondary"
        case .solid(.borderless, _): "borderless"
        case .floating(.content, _): "floating"
        case .floating(.media, _): "floatingOverMedia"
        }
    }
}

/// The button's size: its width, which is also its height.
enum IconButtonMetrics {
    /// The button's width at each control size, at the regular density, before Dynamic Type: 36 points at the regular
    /// size, from 24 at mini to 52 at extra large.
    static let diameters = ControlSizeValues<CGFloat> { size in
        switch size {
        case .mini: 24
        case .small: 30
        case .large: 44
        case .extraLarge: 52
        default: 36
        }
    }

    /// The button's width at `size` and `density`, before Dynamic Type, on the 2-point grid.
    static func diameter(_ size: ControlSize, density: Theme.Density) -> CGFloat {
        Spacing.onGrid(diameters[size] * density.scale)
    }

    /// How far the button grows with Dynamic Type: with the text, up to twice its size.
    static let growth = DynamicTypeGrowth.twice

    /// A button `diameter` wide while text is drawn at `textScale` times its default size: it grows with larger
    /// text, up to ``growth``'s maximum, and keeps its size for smaller text.
    static func diameter(_ diameter: CGFloat, textScale: CGFloat) -> CGFloat {
        growth.scaled(diameter, textScale: textScale)
    }

    /// The symbol's size as a share of the button's width: a little under half, so the symbol has room around it on
    /// every surface, as the system's icon buttons do.
    static let symbolScale: CGFloat = 0.45

    /// The symbol's size inside a button `diameter` wide: ``symbolScale`` of it, in whole points.
    static func symbolSize(forDiameter diameter: CGFloat) -> CGFloat {
        (diameter * symbolScale).rounded()
    }

    /// The symbol's look inside a button `diameter` wide: a label's weight at ``symbolSize(forDiameter:)``, in the
    /// colour the button gives it.
    static func symbol(forDiameter diameter: CGFloat) -> TextLook {
        TextLook(.label, pointSize: symbolSize(forDiameter: diameter), coloring: .inherited)
    }
}

/// Draws an icon button in its style.
private struct IconButtonChromeStyle: ButtonStyle {
    let style: IconButton.Style

    func makeBody(configuration: Configuration) -> some View {
        IconButtonChrome(configuration: configuration, style: style)
    }
}

private struct IconButtonChrome: View {
    let configuration: ButtonStyleConfiguration
    let style: IconButton.Style

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlSize) private var controlSize
    @TextScale(relativeTo: .body) private var textScale

    var body: some View {
        let diameter = IconButtonMetrics.diameter(
            IconButtonMetrics.diameter(controlSize, density: theme.density),
            textScale: textScale
        )
        let shape = theme.corners.squareControl
        let symbol = configuration.label
            .textLook(IconButtonMetrics.symbol(forDiameter: diameter))
            .frame(width: diameter, height: diameter)
        switch style.kind {
        case .floating(let backdrop, let tint):
            symbol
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
        case .solid(let emphasis, let tone):
            let colors = ButtonColors.colors(
                emphasis,
                tone: ButtonColors.tone(tone, role: configuration.role),
                isEnabled: isEnabled,
                in: theme.palette
            )
            symbol
                .foregroundStyle(colors.label)
                .background(colors.fill ?? .clear, in: shape)
                .controlEdge(in: shape, isShown: emphasis != .borderless)
                .viewAccessibility(ButtonChromeLook.labelAccessibility)
                .pressResponse(isPressed: configuration.isPressed, settles: emphasis != .borderless)
        }
    }
}
