import SwiftUI

/// A brand's type: the system font in one of its designs, or a custom font family, and the weight of each
/// ``TextRole``. Every size is one of the system's text styles, so all text follows Dynamic Type.
///
/// ```swift
/// Typography(design: .rounded)                         // the system font, rounded
/// Typography(fontFamily: "Inter")                      // a font family the app bundles and registers
/// Typography(weights: [.label: .bold, .title: .bold])  // heavier buttons and titles
/// ```
///
/// A custom family is sized at each text style's default size and scales with it. The family should include the
/// weights the app uses; SwiftUI picks them by weight within the family. It needn't cover every script: where it has
/// no glyph for a character, such as one in Devanagari, Tamil or Telugu, the system draws that character in its own
/// font for the script, at the same size, so a Latin brand family still shows every language the kit ships. The
/// tests prove that fallback for a Latin-only family in each of those scripts.
///
/// Weights are the theme's one place for how heavy text is: the kit's views take every weight from here, by role,
/// so changing a role's weight changes every view that draws text in that role.
public struct Typography: Sendable, Hashable {
    /// The design of the system font. Ignored when ``fontFamily`` is set.
    public let design: Font.Design
    /// The name of a custom font family, or `nil` for the system font.
    public let fontFamily: String?
    /// The weights the brand gives roles, in place of their standard ones.
    private let weights: [TextRole: Font.Weight]

    /// Type in the system font, in `design`.
    ///
    /// - Parameters:
    ///   - design: The design of the system font.
    ///   - weights: The weight of each role whose standard weight you change; the others keep theirs.
    public init(design: Font.Design = .default, weights: [TextRole: Font.Weight] = [:]) {
        self.design = design
        fontFamily = nil
        self.weights = weights
    }

    /// Type in a custom font family the app bundles and registers, scaled with the system's text styles.
    ///
    /// - Parameters:
    ///   - fontFamily: The family's name, as the app registers it.
    ///   - weights: The weight of each role whose standard weight you change; the others keep theirs.
    public init(fontFamily: String, weights: [TextRole: Font.Weight] = [:]) {
        design = .default
        self.fontFamily = fontFamily
        self.weights = weights
    }

    /// The system font, in its default design, at the standard weights.
    public static let standard = Typography()

    /// The weight of text in `role`: the one this type gives it, else the role's standard weight. Semibold for
    /// ``TextRole/title``, ``TextRole/emphasis``, ``TextRole/price`` and ``TextRole/label``, medium for
    /// ``TextRole/tag`` and heavy for ``TextRole/display``; nil for the other roles, which keep their text style's
    /// own weight (a headline is already emphasised).
    public func weight(for role: TextRole) -> Font.Weight? {
        weights[role] ?? role.standardWeight
    }

    /// The font for text in `style`.
    public func font(_ style: Font.TextStyle) -> Font {
        guard let fontFamily else {
            return .system(style, design: design)
        }
        return .custom(fontFamily, size: Self.pointSize(of: style), relativeTo: style).weight(Self.weight(of: style))
    }

    /// The font at `size` points and `weight`, in the brand's family or design, for type sized by something other
    /// than text, such as the initials that fill an avatar's circle. It doesn't follow Dynamic Type: what sizes it
    /// does. Views reach it through ``TextLook``, which picks the weight by role.
    func font(size: CGFloat, weight: Font.Weight) -> Font {
        guard let fontFamily else {
            return .system(size: size, weight: weight, design: design)
        }
        return .custom(fontFamily, fixedSize: size).weight(weight)
    }

    /// The size of `style` at the default text size: what a custom family is drawn at before Dynamic Type scales it.
    /// A style the table doesn't know is drawn at the body's size.
    static func pointSize(of style: Font.TextStyle) -> CGFloat {
        pointSizes[style] ?? pointSizes[.body] ?? 17
    }

    /// The system's text sizes at the default text size: iOS's Large content size, and macOS's.
    #if os(macOS)
    private static let pointSizes: [Font.TextStyle: CGFloat] = [
        .largeTitle: 26, .title: 22, .title2: 17, .title3: 15, .headline: 13, .body: 13,
        .callout: 12, .subheadline: 11, .footnote: 10, .caption: 10, .caption2: 10
    ]
    #else
    private static let pointSizes: [Font.TextStyle: CGFloat] = [
        .largeTitle: 34, .title: 28, .title2: 22, .title3: 20, .headline: 17, .body: 17,
        .callout: 16, .subheadline: 15, .footnote: 13, .caption: 12, .caption2: 11
    ]
    #endif

    /// The weight the system gives `style`: headlines are emphasised, everything else is regular.
    static func weight(of style: Font.TextStyle) -> Font.Weight {
        #if os(macOS)
        style == .headline ? .bold : .regular
        #else
        style == .headline ? .semibold : .regular
        #endif
    }
}

extension View {
    /// Sets text's font to the theme's for `style`, and only its font: the brand's family or design, sized by Dynamic
    /// Type.
    ///
    /// For text in the palette's colours, use `textRole(_:)`, which sets the font and the colour together and is the
    /// kit's one owner of how text looks. Use this only for text whose colour comes from elsewhere: words over a photo
    /// with `legibilityScrim(edge:)`, or on a surface or in a control that colours its content, such as a card that's a
    /// button, whose disabled look fades its words. With the system font, `.font(.headline)` already takes the brand's
    /// design from the root; this modifier also covers a custom font family. Text that sets its own font keeps it. It
    /// only draws, and writes nothing to the log.
    ///
    /// ```swift
    /// Text(profile.name)
    ///     .textStyle(.title2)          // white, on the scrim over a photo
    ///     .legibilityScrim(edge: .bottom)
    /// ```
    ///
    /// - Made of: the theme's font for the style.
    /// - Used by: an app's words over photos and on surfaces that colour them.
    public func textStyle(_ style: Font.TextStyle) -> some View {
        modifier(TextStyleModifier(style: style))
    }
}

private struct TextStyleModifier: ViewModifier {
    let style: Font.TextStyle

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        content.font(theme.typography.font(style))
    }
}
