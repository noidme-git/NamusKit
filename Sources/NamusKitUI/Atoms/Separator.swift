import SwiftUI

/// A hairline that divides things, such as rows or sections, in the palette's separator colour.
///
/// It runs the full width it's given, or starts a step of the theme's spacing in, as list rows do so the line lines
/// up with their text. The line is one pixel of the screen it's drawn on and is decoration, so VoiceOver skips it.
///
/// ```swift
/// VStack(spacing: 0) {
///     row
///     Separator(leadingInset: \.large)
///     row
/// }
/// ```
public struct Separator: View {
    private let leadingInset: KeyPath<Spacing, CGFloat>?

    /// Creates a separator.
    ///
    /// - Parameter leadingInset: The step of the theme's spacing the line starts in from the leading edge, such as
    ///   `\.large`; nil, the default, for the full width.
    public init(leadingInset: KeyPath<Spacing, CGFloat>? = nil) {
        self.leadingInset = leadingInset
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale

    /// The separator.
    public var body: some View {
        Rectangle()
            .fill(theme.palette.separator)
            .frame(height: Self.thickness(displayScale: displayScale))
            .frame(maxWidth: .infinity)
            .padding(.leading, Self.inset(leadingInset, in: theme.spacing))
            .accessibilityHidden(true)
    }

    /// The line's thickness: one pixel of a screen of `displayScale` pixels a point.
    nonisolated static func thickness(displayScale: CGFloat) -> CGFloat {
        Theme.BorderWidth.hairline.points(displayScale: displayScale)
    }

    /// How far in the line starts: the step `inset` of `spacing`, or nothing.
    nonisolated static func inset(_ inset: KeyPath<Spacing, CGFloat>?, in spacing: Spacing) -> CGFloat {
        inset.map { spacing[keyPath: $0] } ?? 0
    }
}

#Preview {
    EveryThemePreview {
        VStack(alignment: .leading) {
            Text(verbatim: "Full width")
            Separator()
            Text(verbatim: "Inset")
            Separator(leadingInset: \.large)
        }
    }
}
