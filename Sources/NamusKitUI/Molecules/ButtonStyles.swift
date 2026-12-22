import SwiftUI

/// A button filled with a tone: the main action of a screen.
///
/// The label is the tone's content colour on its fill, which reads at WCAG AA. The size follows `controlSize`; to
/// stretch the button across its container, give its label a flexible frame:
///
/// ```swift
/// Button { save() } label: {
///     Text("Continue").frame(maxWidth: .infinity)
/// }
/// .buttonStyle(.primary)
/// .controlSize(.large)
/// ```
///
/// A button that deletes or ends something says so with its role, which draws it in the danger tone and which menus,
/// alerts and swipe actions read too. For a button in the danger tone that deletes nothing, give the style the tone:
///
/// ```swift
/// Button("Delete Album", role: .destructive) { deleteAlbum() }
///     .buttonStyle(.primary)
/// Button("Report a Problem") { report() }
///     .buttonStyle(PrimaryButtonStyle(tone: .danger))
/// ```
///
/// Its shape, padding, edge and motion come from the theme: a capsule or a rounded rectangle, padded for the theme's
/// density. Pressed, it dims and settles a little (only dims with Reduce Motion); disabled, it turns neutral; loading
/// (``SwiftUI/View/buttonLoading(_:)``), a spinner takes its symbol's place. It takes taps over at least
/// ``HitArea/minimumSize`` in each direction.
///
/// VoiceOver reads the button as the system does, by its label, as a button, and Voice Control answers to the label's
/// words. The style only draws, and writes nothing to the log: the button's action writes what it does. Don't give a
/// screen more than one: it's the main action, and the actions beside it are ``SecondaryButtonStyle``'s.
///
/// - Made of: the tone's fill and content colour, in the theme's button shape and padding, and the system's spinner
///   while it loads.
/// - Used by: ``SecurityCodeCard``'s Mark as verified, ``ActionBar``'s main action, such as ``PermissionPrompt``'s
///   Continue and Open Settings, ``CelebrationOverlay``'s first action, ``EmptyState``'s retry, ``LockTemplate``'s
///   unlock button, ``ReportForm``'s Send report,
///   ``BundlePicker``'s add, ``VoiceSearchOverlay``'s Try Again, and an app's main actions.
public struct PrimaryButtonStyle: ButtonStyle {
    private let tone: Tone
    private let shape: ButtonBorderShape?

    /// Creates the style in `tone`, in `shape`, or in the theme's button shape when `shape` is `nil`.
    public init(tone: Tone = .accent, shape: ButtonBorderShape? = nil) {
        self.tone = tone
        self.shape = shape
    }

    /// Draws the button.
    public func makeBody(configuration: Configuration) -> some View {
        SolidButtonChrome(configuration: configuration, emphasis: .prominent, tone: tone, shape: shape)
    }
}

/// A button tinted with a tone: an action beside the main one.
///
/// The label is the tone's text colour on the tone's quiet surface. Otherwise it behaves as ``PrimaryButtonStyle``
/// does, including the danger tone for a destructive role.
///
/// ```swift
/// Button("Add to Wishlist") { save() }
///     .buttonStyle(.secondary)
/// Button("Leave Group", role: .destructive) { leave() }
///     .buttonStyle(.secondary)
/// ```
///
/// VoiceOver reads the button as the system does, by its label, as a button. It only draws, and writes nothing to the
/// log; the button's action writes what it does. Don't use it for a screen's main action: that's
/// ``PrimaryButtonStyle``.
///
/// - Made of: the tone's quiet surface and text colour, in the theme's button shape and padding.
/// - Used by: ``SecurityCodeCard``'s Scan code and Copy, ``ActionBar``,
///   ``ProviderCard``'s actions,
///   ``CelebrationOverlay``'s second action, ``CouponField``, ``CheckedField``'s button,
///   ``ListingRow``'s add,
///   ``LocationPicker``'s current location,
///   ``FactList``'s Request details in a ``ProfileSection``, ``GatedContent``, ``NumberPad``, ``RatingBreakdown``'s
///   Write a review, ``ShareCodeTemplate``'s share and scan, ``GeneratedAnswerCard``'s Try Again and chosen rating
///   in words, and an app's actions beside the main one.
public struct SecondaryButtonStyle: ButtonStyle {
    private let tone: Tone
    private let shape: ButtonBorderShape?

    /// Creates the style in `tone`, in `shape`, or in the theme's button shape when `shape` is `nil`.
    public init(tone: Tone = .accent, shape: ButtonBorderShape? = nil) {
        self.tone = tone
        self.shape = shape
    }

    /// Draws the button.
    public func makeBody(configuration: Configuration) -> some View {
        SolidButtonChrome(configuration: configuration, emphasis: .tinted, tone: tone, shape: shape)
    }
}

/// A button that floats over content, on the surface the theme gives floating controls, or controls over media.
///
/// The theme decides what that surface is: Liquid Glass in the glass family, an opaque raised surface in the elevated
/// one, and so on, each following the accessibility settings. The label takes the colour that reads on what the
/// surface draws. Where the surface is glass, the glass answers a press; elsewhere the button dims and settles a
/// little, as ``PrimaryButtonStyle`` does. Given a tint, the surface takes the tone's fill, as a prominent action
/// does.
///
/// A destructive role draws the button in danger: on a tinted or clear surface the surface turns danger, keeping a
/// white label over media; otherwise the label does. A disabled button is neutral and its label faded.
///
/// ```swift
/// Button("Done") { finish() }
///     .buttonStyle(.floating(tint: .accent))
/// Button("Retake") { retake() }
///     .buttonStyle(.floating(over: .media))
/// ```
///
/// VoiceOver reads the button as the system does, by its label, as a button. The style only draws, and writes nothing
/// to the log: the button's action writes what it does. Don't use it for a button that sits in content, such as in a
/// list or a form: that's ``SecondaryButtonStyle``.
///
/// - Made of: the theme's floating surface, or its surface over media, in the button shape.
/// - Used by: ``ScanOverlay``'s Try Again, and an app's controls over content and over photos.
public struct FloatingButtonStyle: ButtonStyle {
    /// What a floating button sits over.
    public enum Backdrop: Sendable, Hashable, CaseIterable {
        /// The app's own content: the surface of ``SurfaceRole/floatingControl``.
        case content
        /// Photos and video: the surface of ``SurfaceRole/overlayOnMedia``.
        case media

        /// The surface role of a button over this backdrop.
        var role: SurfaceRole {
            switch self {
            case .content: .floatingControl
            case .media: .overlayOnMedia
            }
        }
    }

    private let backdrop: Backdrop
    private let tint: Tone?
    private let shape: ButtonBorderShape?

    /// Creates the style.
    ///
    /// - Parameters:
    ///   - backdrop: What the button floats over: content by default.
    ///   - tint: A tone whose fill the surface takes, or `nil` for the surface's own look.
    ///   - shape: The button's shape, or `nil` for the theme's button shape.
    public init(over backdrop: Backdrop = .content, tint: Tone? = nil, shape: ButtonBorderShape? = nil) {
        self.backdrop = backdrop
        self.tint = tint
        self.shape = shape
    }

    /// Draws the button.
    public func makeBody(configuration: Configuration) -> some View {
        FloatingButtonChrome(configuration: configuration, backdrop: backdrop, tint: tint, shape: shape)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    /// A button filled with the accent: the main action of a screen. A destructive role fills it with danger.
    public static var primary: PrimaryButtonStyle {
        PrimaryButtonStyle()
    }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    /// A button tinted with the accent: an action beside the main one.
    public static var secondary: SecondaryButtonStyle {
        SecondaryButtonStyle()
    }
}

extension ButtonStyle where Self == FloatingButtonStyle {
    /// A button that floats over content, on the theme's floating surface.
    public static var floating: FloatingButtonStyle {
        FloatingButtonStyle()
    }

    /// A button that floats over `backdrop`, its surface tinted with `tint` if one is given.
    public static func floating(
        over backdrop: FloatingButtonStyle.Backdrop = .content,
        tint: Tone? = nil
    ) -> FloatingButtonStyle {
        FloatingButtonStyle(over: backdrop, tint: tint)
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
    @Environment(\.isButtonLoading) private var isLoading
    @Environment(\.isFocused) private var isFocused
    @Environment(\.controlSize) private var controlSize

    var body: some View {
        let metrics = ButtonMetrics(controlSize, sizes: theme.sizes)
        let shape = shape ?? theme.corners.button
        let tone = ButtonColors.tone(tone, role: configuration.role)
        // A loading button takes no taps, but keeps the look of one that can be tapped.
        let colors = ButtonColors.colors(emphasis, tone: tone, isEnabled: isEnabled || isLoading, in: theme.palette)
        ButtonBusyLabel(content: configuration.label, spinnerTint: AnyShapeStyle(colors.label))
            .textLook(.controlLabel(metrics.textStyle))
            .multilineTextAlignment(.center)
            .foregroundStyle(colors.label)
            .padding(.vertical, metrics.padding.vertical)
            .padding(.horizontal, metrics.horizontalPadding(in: shape))
            .background(colors.fill ?? .clear, in: shape)
            .controlEdge(in: shape)
            .focusRing(isFocused: isFocused, in: shape)
            .viewAccessibility(ButtonChromeLook.labelAccessibility)
            .pressResponse(isPressed: configuration.isPressed)
    }
}

/// A button on a floating surface: the surface the theme gives its backdrop's role, interactive, in the theme's button
/// shape unless the style gives one. The surface colours the label for what it draws, from the button's role and
/// state, and a loading button's spinner takes the same colour. Pressed, it dims, and settles as a solid button does
/// unless the surface is Liquid Glass, which answers the press itself.
struct FloatingButtonChrome: View {
    let configuration: ButtonStyleConfiguration
    let backdrop: FloatingButtonStyle.Backdrop
    let tint: Tone?
    let shape: ButtonBorderShape?

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isButtonLoading) private var isLoading
    @Environment(\.isFocused) private var isFocused
    @Environment(\.controlSize) private var controlSize

    var body: some View {
        let metrics = ButtonMetrics(controlSize, sizes: theme.sizes)
        let shape = shape ?? theme.corners.button
        // A loading button takes no taps, but keeps the look of one that can be tapped.
        let surface = SurfaceRequest(
            role: backdrop.role,
            tint: tint,
            isInteractive: true,
            content: SurfaceContent(role: configuration.role, isEnabled: isEnabled || isLoading)
        )
        let labelColour = SurfaceLook(surface, in: theme).foreground.shapeStyle
        ButtonBusyLabel(content: configuration.label, spinnerTint: labelColour)
            .textLook(.controlLabel(metrics.textStyle))
            .multilineTextAlignment(.center)
            .padding(.vertical, metrics.padding.vertical)
            .padding(.horizontal, metrics.horizontalPadding(in: shape))
            .surface(surface, in: shape)
            .focusRing(isFocused: isFocused, in: shape)
            .viewAccessibility(ButtonChromeLook.labelAccessibility)
            .pressResponse(isPressed: configuration.isPressed, settles: !theme.drawsGlass(for: backdrop.role))
    }
}

#Preview("Button styles") {
    ThemesPreview {
        VStack(alignment: .leading) {
            Button(String("Continue")) {}
                .buttonStyle(.primary)
            Button(String("Delete"), role: .destructive) {}
                .buttonStyle(.primary)
            Button(String("Continue")) {}
                .buttonStyle(.primary)
                .disabled(true)
        }
        VStack(alignment: .leading) {
            Button(String("Later")) {}
                .buttonStyle(.secondary)
            Button(String("Leave"), role: .destructive) {}
                .buttonStyle(.secondary)
            Button(String("Done")) {}
                .buttonStyle(.floating(tint: .accent))
            Button(String("Done")) {}
                .buttonStyle(.floating)
                .disabled(true)
        }
    }
}
