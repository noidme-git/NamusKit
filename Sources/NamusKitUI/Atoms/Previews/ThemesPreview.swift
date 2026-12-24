import SwiftUI

/// Draws its content in every built-in theme, light and dark side by side, each on the theme's background: what an
/// atom's preview shows, so a change is seen in every family at once.
///
/// ```swift
/// #Preview("Indicator dot") {
///     ThemesPreview {
///         IndicatorDot(isActive: true)
///         IndicatorDot(isActive: false)
///     }
/// }
/// ```
struct ThemesPreview<Content: View>: View {
    private let content: Content

    /// Draws `content`, laid out in a row, in every built-in theme.
    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Theme.Family.allCases, id: \.self) { family in
                    HStack(spacing: 0) {
                        ThemesPreviewCell(name: family.previewName, content: content)
                            .environment(\.colorScheme, .light)
                        ThemesPreviewCell(name: family.previewName, content: content)
                            .environment(\.colorScheme, .dark)
                    }
                    .theme(family.theme)
                }
            }
        }
    }
}

extension Theme.Family {
    /// The family's name over its previews, such as "High contrast": for developers, so not localised.
    package var previewName: String {
        switch self {
        case .glass: "Glass"
        case .solid: "Solid"
        case .elevated: "Elevated"
        case .outlined: "Outlined"
        case .immersive: "Immersive"
        case .highContrast: "High contrast"
        }
    }
}

/// The content in one theme and appearance, under the theme's name, on its background.
private struct ThemesPreviewCell<Content: View>: View {
    let name: String
    let content: Content

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            Text(verbatim: name)
                .textRole(.caption)
            HStack(spacing: theme.spacing.medium) {
                content
            }
        }
        .padding(theme.spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(.background)
    }
}
