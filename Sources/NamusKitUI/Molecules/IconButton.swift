import NamusKitCore
import SwiftUI

/// A button showing only a symbol, with a name for VoiceOver and pointer tooltips.
///
/// The name is required, so the button is never silent to VoiceOver, which reads it as a button, and Voice Control
/// answers to it: it's the first of the names Voice Control lists for the button, which is all it shows. To have it
/// answer to other words people might say for the symbol too, add them after the name with
/// `accessibilityInputLabels(_:)`. It's as tall as it's wide: a circle where the theme's controls are capsules, else a
/// square with the theme's medium corners, as its buttons have. Its size follows `controlSize` and the theme's density,
/// and grows with Dynamic Type; taps count over at least ``HitArea/minimumSize`` in each direction. An app changes its
/// sizes, symbol and shape for every icon button, or for one part of it, with ``IconButtonTokens``. Its styles use the
/// words of SwiftUI's and the kit's button styles, and a destructive role draws any of them in danger, as those styles
/// do.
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
/// Give it a count, such as a cart's, and a ``Badge`` shows it over the symbol's top trailing corner, inside the
/// button, at the top leading corner in right-to-left languages. The button stays one control: VoiceOver reads its
/// name, then the count, "Cart, 3", or "More than 99" above the badge's maximum, and a tap on the badge is the
/// button's. A count of zero or less shows none.
///
/// ```swift
/// IconButton("Cart", systemImage: "cart", style: .floating, badge: cart.count) { openCart() }
/// ```
///
/// Each tap is written to the log at info, under "ui.icon-button", with the button's style and role: never its name,
/// its symbol or its count, which the app chose.
///
/// Don't use it for an action that needs words to be understood, such as "Place order": give that a button with a
/// title.
///
/// - Made of: a `Button` labelled by its name and an ``Icon`` of its symbol, in the style's surface or colours from the
///   theme, and a ``Badge`` with its count over the symbol's corner.
/// - Used by: ``AnswerCard``'s Comment,
///   ``CaptureControls``' close, flash and flip,
///   ``StoryViewer``'s close,
///   ``DataTable``'s remove buttons,
///   ``CollectionCard``, ``Carousel``'s Pause and Play,
///   ``ActionBar``'s leading actions,
///   ``Banner``'s close button, ``Bubble``'s Try Again, ``LinkCard``, ``MediaControls``, ``MediaViewer``,
///   ``NumberPad``'s delete and biometrics keys, ``SwipeActionBar``'s buttons, ``DecoratedAvatar``'s edit button,
///   ``CallRow``, ``Composer``'s attach and camera, ``CopyableText``, ``FilterBar``, ``FilterToken``, ``FindBar``'s up
///   and down buttons, ``FormField``,
///   ``JumpButton``, ``PagedFeedTemplate``'s mute, ``PeoplePicker``'s buttons on the faces of those chosen,
///   ``PlacePickerTemplate``'s recentre button, ``ProductCard``'s add button,
///   ``ProfileCard``'s View Profile, ``OngoingBar``, ``QuantityStepper``, ``QuoteBar``, ``ReactionPicker``,
///   ``RecordingBar``, ``RequestRow``'s Accept and Decline, ``SearchField``, ``SearchSuggestionRow``, ``SendButton``,
///   ``SponsoredMark``,
///   ``TipCardStyle``'s close button,
///   ``TransferOverlay``, ``VoiceClipPlayer``,
///   ``GeneratedAnswerCard``'s ratings, ``VoiceSearchOverlay``'s Close and Stop,
///   and an app's toolbars, cards and media.
public struct IconButton: View {
    /// How an icon button is drawn: ``borderless``, as SwiftUI's borderless buttons are, or ``primary``,
    /// ``secondary`` or ``floating``, as the kit's button styles are; in the accent or in another tone.
    public struct Style: Sendable, Hashable {
        /// What draws the button.
        let kind: IconButtonKind

        /// The symbol alone, in the accent's text colour, as a borderless button draws its label; with Button Shapes
        /// on, inside the theme's control edge, so it shows it's a button.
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
    /// VoiceOver's name for the button where its name alone doesn't say what it acts on; nil to read its name.
    private let spokenName: Text?
    private let systemImage: String
    private let style: Style
    private let role: ButtonRole?
    private let otherNames: [Text]
    private let badge: IconButtonBadge?
    /// What a pointer's tooltip shows where it says more than the name, such as why the button is dimmed; nil to show
    /// the name.
    private let tooltip: Text?
    private let action: () -> Void

    /// Creates an icon button named by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: The button's name, for VoiceOver and tooltips.
    ///   - systemImage: The SF Symbol to show.
    ///   - style: How the button is drawn.
    ///   - role: The button's role; a destructive role draws any style in danger.
    ///   - badge: A count shown over the symbol's corner, such as a cart's; zero, the default, shows none.
    ///   - action: What the button does.
    public init(
        _ titleKey: LocalizedStringKey,
        systemImage: String,
        style: Style = .borderless,
        role: ButtonRole? = nil,
        badge: Int = 0,
        action: @escaping () -> Void
    ) {
        self.init(
            title: Text(titleKey), systemImage: systemImage, style: style, role: role,
            badge: IconButtonBadge(count: badge), action: action
        )
    }

    /// Creates an icon button named by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        systemImage: String,
        style: Style = .borderless,
        role: ButtonRole? = nil,
        badge: Int = 0,
        action: @escaping () -> Void
    ) {
        self.init(
            title: Text(titleResource), systemImage: systemImage, style: style, role: role,
            badge: IconButtonBadge(count: badge), action: action
        )
    }

    /// Creates an icon button named by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        systemImage: String,
        style: Style = .borderless,
        role: ButtonRole? = nil,
        badge: Int = 0,
        action: @escaping () -> Void
    ) {
        self.init(
            title: Text(title), systemImage: systemImage, style: style, role: role,
            badge: IconButtonBadge(count: badge), action: action
        )
    }

    /// Creates an icon button named by a `Text`, such as a formatted one or one from the kit's own strings.
    ///
    /// - Parameters:
    ///   - title: The button's name, for VoiceOver and tooltips.
    ///   - systemImage: The SF Symbol to show.
    ///   - style: How the button is drawn.
    ///   - role: The button's role; a destructive role draws any style in danger.
    ///   - badge: A count shown over the symbol's corner, such as a cart's; zero, the default, shows none.
    ///   - action: What the button does.
    public init(
        _ title: Text,
        systemImage: String,
        style: Style = .borderless,
        role: ButtonRole? = nil,
        badge: Int = 0,
        action: @escaping () -> Void
    ) {
        self.init(
            title: title, systemImage: systemImage, style: style, role: role,
            badge: IconButtonBadge(count: badge), action: action
        )
    }

    /// Creates an icon button named by a `Text` that Voice Control also answers to by `otherNames`, with `badge` over
    /// it: for the kit's own buttons, whose words for a symbol are its own, and whose counts sit and read their way.
    /// Where `spokenName` is given, VoiceOver reads it in place of the name, saying what the button acts on where
    /// several alike are on the screen, as each card's Share in a grid, "Share Birthday ideas"; Voice Control answers
    /// to the name, which it shows and the tooltip keeps, then to `spokenName`, then to `otherNames`. Where `tooltip`
    /// is given, a pointer's tooltip shows it in place of the name, such as the name and why the button is dimmed.
    init(
        title: Text,
        spokenName: Text? = nil,
        otherNames: [Text] = [],
        systemImage: String,
        style: Style,
        role: ButtonRole?,
        badge: IconButtonBadge? = nil,
        tooltip: Text? = nil,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.spokenName = spokenName
        self.otherNames = otherNames
        self.systemImage = systemImage
        self.style = style
        self.role = role
        self.badge = badge.flatMap { $0.count > 0 ? $0 : nil }
        self.tooltip = tooltip
        self.action = action
    }

    @EnvironmentLog private var log
    @Environment(\.isEnabled) private var isEnabled

    /// The button.
    public var body: some View {
        let isEnabled = isEnabled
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
        .viewAccessibility(accessibility) { (_: IconButtonAction) in
            // A disabled button never acts, however it's asked.
            if isEnabled {
                tap(log: log)
            }
        }
        .help(help)
        .overlay(alignment: badge?.placement.alignment ?? .topTrailing) {
            if let badge {
                IconButtonBadgeMark(badge: badge)
            }
        }
    }

    /// What a pointer's tooltip shows: the name, since the symbol has no words of its own, or the kit's fuller words
    /// where it gave some.
    var help: Text {
        tooltip ?? title
    }

    /// What VoiceOver hears of the button (``accessibility(title:spokenName:otherNames:badge:)``).
    var accessibility: ViewAccessibility {
        Self.accessibility(title: title, spokenName: spokenName, otherNames: otherNames, badge: badge)
    }

    /// What VoiceOver hears of a button named `title`: its name, or `spokenName` where the kit gave one, as a button,
    /// the system's trait, then its badge's count, where it has one. Voice Control answers to the name, which pointer
    /// tooltips show, since the symbol has no words of its own, then to the spoken name and `otherNames`. Activating
    /// it, as VoiceOver's double tap, Voice Control's "Tap" and Full Keyboard Access do, runs ``tap(log:)``, as a touch
    /// does, so it's written alike.
    nonisolated static func accessibility(
        title: Text,
        spokenName: Text? = nil,
        otherNames: [Text] = [],
        badge: IconButtonBadge?
    ) -> ViewAccessibility {
        let names = [title] + (spokenName.map { [$0] } ?? []) + otherNames
        return ViewAccessibility(
            label: .words(.given(spokenName ?? title)),
            value: badge?.spokenCount,
            activation: ViewAccessibility.ActionValue(IconButtonAction.tap),
            inputLabels: names.map(ViewAccessibility.Words.given)
        )
    }

    /// What a tap does: writes it to `log`, then runs the action.
    func tap(log: Log) {
        IconButtonEvents(log: log).tapped(style: style, role: role)
        action()
    }
}

/// What activating an icon button asks for, through VoiceOver, Voice Control or Full Keyboard Access: its tap.
enum IconButtonAction: Hashable, Sendable {
    /// Run the button's tap.
    case tap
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
    @Environment(\.isFocused) private var isFocused
    @Environment(\.controlSize) private var controlSize
    @TextScale(relativeTo: .body) private var textScale

    var body: some View {
        let metrics = IconButtonMetrics(theme.components.iconButton, size: controlSize, in: theme, textScale: textScale)
        let shape = metrics.shape
        let symbol = configuration.label
            .textLook(metrics.symbol)
            .frame(width: metrics.diameter, height: metrics.diameter)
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
                .focusRing(isFocused: isFocused, in: shape)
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
                .controlEdge(in: shape, isBorderless: emphasis == .borderless)
                .focusRing(isFocused: isFocused, in: shape)
                .viewAccessibility(ButtonChromeLook.labelAccessibility)
                .pressResponse(isPressed: configuration.isPressed, settles: emphasis != .borderless)
        }
    }
}

#Preview("Icon button") {
    ThemesPreview {
        IconButton(String("Share"), systemImage: "square.and.arrow.up") {}
        IconButton(String("Add"), systemImage: "plus", style: .primary) {}
        IconButton(String("Delete"), systemImage: "trash", style: .secondary, role: .destructive) {}
        IconButton(String("Favourite"), systemImage: "star.fill", style: .borderless(.warning)) {}
        IconButton(String("Close"), systemImage: "xmark", style: .floating) {}
        IconButton(String("Close"), systemImage: "xmark", style: .floating(tint: .accent)) {}
            .disabled(true)
    }
}

#Preview("Icon button sizes") {
    ThemesPreview {
        ForEach(ControlSize.allCases, id: \.self) { size in
            IconButton(String("Add"), systemImage: "plus", style: .secondary) {}
                .controlSize(size)
        }
        IconButton(String("Add"), systemImage: "plus", style: .secondary) {}
            .componentTokens(\.iconButton, IconButtonTokens(diameters: [.regular: 40], shape: .roundedRectangle))
    }
}
