import SwiftUI

/// A brand's type: the system font in one of its designs, or a custom font family. Every size is one of the
/// system's text styles, so all text follows Dynamic Type.
///
/// ```swift
/// Typography(design: .rounded)          // the system font, rounded
/// Typography(fontFamily: "Inter")       // a font family the app bundles and registers
/// ```
///
/// A custom family is sized at each text style's default size and scales with it. The family should include the
/// weights the app uses; SwiftUI picks them by weight within the family.
public struct Typography: Sendable, Hashable {
    /// The design of the system font. Ignored when ``fontFamily`` is set.
    public let design: Font.Design
    /// The name of a custom font family, or `nil` for the system font.
    public let fontFamily: String?

    /// Type in the system font, in `design`.
    public init(design: Font.Design = .default) {
        self.design = design
        fontFamily = nil
    }

    /// Type in a custom font family the app bundles and registers, scaled with the system's text styles.
    public init(fontFamily: String) {
        design = .default
        self.fontFamily = fontFamily
    }

    /// The system font, in its default design.
    public static let standard = Typography()

    /// The font for text in `style`.
    public func font(_ style: Font.TextStyle) -> Font {
        guard let fontFamily else {
            return .system(style, design: design)
        }
        return .custom(fontFamily, size: Self.pointSize(of: style), relativeTo: style).weight(Self.weight(of: style))
    }

    /// The font at `size` points and `weight`, in the brand's family or design, for type sized by something other
    /// than text, such as the initials that fill an avatar's circle. It doesn't follow Dynamic Type: what sizes it
    /// does.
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
    /// Draws text in the theme's font for `style`: the brand's family or design, sized by Dynamic Type.
    ///
    /// With the system font, `.font(.headline)` already takes the brand's design from the root. This modifier also
    /// covers a custom font family, so it's the one call that's right for every brand. Text that sets its own font
    /// keeps it.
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
