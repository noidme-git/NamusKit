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
/// density. Pressed, it dims and settles a little (only dims with Reduce Motion); disabled, it turns neutral. It takes
/// taps over at least ``HitArea/minimumSize`` in each direction.
///
/// VoiceOver reads the button as the system does, by its label, as a button, and Voice Control answers to the label's
/// words. The style only draws, and writes nothing to the log: the button's action writes what it does. Don't give a
/// screen more than one: it's the main action, and the actions beside it are ``SecondaryButtonStyle``'s.
///
/// - Made of: the tone's fill and content colour, in the theme's button shape and padding.
/// - Used by: ``SecurityCodeCard``'s Mark as verified, and an app's main actions.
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
/// - Used by: ``SecurityCodeCard``'s Scan code and Copy, and an app's actions beside the main one.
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
/// - Used by: an app's controls over content and over photos.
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

/// A button drawn as its words alone, in a tone: an action inside content, such as "See all" beside a section's title
/// or "Read more" under a description.
///
/// ```swift
/// Button("See All") { showAll() }
///     .buttonStyle(TextButtonStyle())
/// Button("Report a Problem") { report() }
///     .buttonStyle(TextButtonStyle(tone: .danger))
/// ```
///
/// The words are in the control-label look at the subheadline size, in the tone's text colour, which reads on every
/// surface; a destructive role draws them in danger. Disabled, they turn to the secondary text colour, as every
/// borderless kit button does. Pressed, they dim without settling. The button shows the theme's focus ring in its small
/// controls' shape, takes taps over at least ``HitArea/minimumSize`` in each direction, and wraps its words rather than
/// cutting them short.
///
/// VoiceOver reads the button as the system does, by its words, as a button, and Voice Control answers to them. The
/// style only draws, and writes nothing to the log: the button's action writes what it does. Don't use it for a
/// screen's main action, which is ``PrimaryButtonStyle``'s, or for an action that needs a shape to be found, which is
/// ``SecondaryButtonStyle``'s.
///
/// - Made of: the label in the control-label text look and the tone's text colour, the theme's focus ring and press.
/// - Used by: ``SectionHeader``, ``ExpandableText``, ``Banner``'s actions, ``CompletenessCard``'s next step,
///   ``SharedContactCard``'s actions, and an app's actions inside content.
public struct TextButtonStyle: ButtonStyle {
    private let tone: Tone

    /// Creates the style in `tone`: the accent by default.
    public init(tone: Tone = .accent) {
        self.tone = tone
    }

    /// Draws the button.
    public func makeBody(configuration: Configuration) -> some View {
        TextButtonChrome(configuration: configuration, tone: tone)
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
        VStack(alignment: .leading) {
            Button(String("See all")) {}
                .buttonStyle(TextButtonStyle())
            Button(String("See all")) {}
                .buttonStyle(TextButtonStyle())
                .disabled(true)
        }
    }
}
