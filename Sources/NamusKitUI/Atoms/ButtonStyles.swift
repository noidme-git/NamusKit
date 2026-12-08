import SwiftUI

/// A button filled with a tone: the main action of a screen.
///
/// The label is the tone's content colour on its fill, which reads at WCAG AA. A button with a destructive role is
/// drawn in the danger tone. The size follows `controlSize`; to stretch the button across its container, give its
/// label a flexible frame:
///
/// ```swift
/// Button { save() } label: {
///     Text("Continue").frame(maxWidth: .infinity)
/// }
/// .buttonStyle(.primary)
/// .controlSize(.large)
/// ```
///
/// Pressed, it dims and settles a little (only dims with Reduce Motion); disabled, it turns neutral. It takes taps
/// over at least ``HitArea/minimumSize`` in each direction.
public struct PrimaryButtonStyle: ButtonStyle {
    private let tone: Tone
    private let shape: ButtonBorderShape

    /// Creates the style in `tone`, in `shape`.
    public init(tone: Tone = .accent, shape: ButtonBorderShape = .capsule) {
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
public struct SecondaryButtonStyle: ButtonStyle {
    private let tone: Tone
    private let shape: ButtonBorderShape

    /// Creates the style in `tone`, in `shape`.
    public init(tone: Tone = .accent, shape: ButtonBorderShape = .capsule) {
        self.tone = tone
        self.shape = shape
    }

    /// Draws the button.
    public func makeBody(configuration: Configuration) -> some View {
        SolidButtonChrome(configuration: configuration, emphasis: .tinted, tone: tone, shape: shape)
    }
}

/// A button on a glass surface: a control that floats over content.
///
/// Like SwiftUI's `.glass` button style, with the kit's sizes and minimum tap area, clear glass on every iOS 26
/// release, and the glass surface's accessibility paths (a solid surface with Reduce Transparency, regular glass
/// for clear with Increase Contrast). The label takes the colour that reads on what the surface draws.
///
/// A destructive role turns tinted glass and clear glass to danger, keeping the label white on clear glass, and draws
/// the label in danger's colour on untinted regular glass. A disabled button's glass is neutral and its label faded.
///
/// ```swift
/// Button("Done") { finish() }
///     .buttonStyle(.glassSurface(.regular.tinted()))
/// ```
public struct GlassSurfaceButtonStyle: ButtonStyle {
    private let glass: GlassSurfaceStyle
    private let shape: ButtonBorderShape

    /// Creates the style on `glass`, in `shape`. The glass reacts to touch while the button is enabled.
    public init(_ glass: GlassSurfaceStyle = .regular, shape: ButtonBorderShape = .capsule) {
        self.glass = glass
        self.shape = shape
    }

    /// Draws the button.
    public func makeBody(configuration: Configuration) -> some View {
        GlassButtonChrome(configuration: configuration, glass: glass, shape: shape)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    /// A button filled with the accent: the main action of a screen.
    public static var primary: PrimaryButtonStyle {
        PrimaryButtonStyle()
    }

    /// A button filled with the danger tone: an action that deletes or ends something.
    public static var destructive: PrimaryButtonStyle {
        PrimaryButtonStyle(tone: .danger)
    }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    /// A button tinted with the accent: an action beside the main one.
    public static var secondary: SecondaryButtonStyle {
        SecondaryButtonStyle()
    }
}

extension ButtonStyle where Self == GlassSurfaceButtonStyle {
    /// A button on regular glass: a control that floats over content.
    public static var glassSurface: GlassSurfaceButtonStyle {
        GlassSurfaceButtonStyle()
    }

    /// A button on glass of `style`, such as `.clear` over a photo.
    public static func glassSurface(_ style: GlassSurfaceStyle) -> GlassSurfaceButtonStyle {
        GlassSurfaceButtonStyle(style)
    }
}
