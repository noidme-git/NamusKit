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
                ForEach(PreviewTheme.all) { family in
                    HStack(spacing: 0) {
                        ThemesPreviewCell(name: family.name, content: content)
                            .environment(\.colorScheme, .light)
                        ThemesPreviewCell(name: family.name, content: content)
                            .environment(\.colorScheme, .dark)
                    }
                    .theme(family.theme)
                }
            }
        }
    }
}

/// A built-in theme and its name.
struct PreviewTheme: Identifiable {
    /// The family's name, such as "Glass".
    let name: String
    /// The family, in the system's colours.
    let theme: Theme

    var id: String {
        name
    }

    /// Every built-in family, the default first.
    static let all = [
        PreviewTheme(name: "Glass", theme: .glass),
        PreviewTheme(name: "Solid", theme: .solid),
        PreviewTheme(name: "Elevated", theme: .elevated),
        PreviewTheme(name: "Outlined", theme: .outlined),
        PreviewTheme(name: "Immersive", theme: .immersive),
        PreviewTheme(name: "High contrast", theme: .highContrast)
    ]
}

/// The content in one theme and appearance, under the theme's name, on its background.
private struct ThemesPreviewCell<Content: View>: View {
    let name: String
    let content: Content

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            Text(verbatim: name)
                .textStyle(.caption)
                .foregroundStyle(theme.palette.secondaryText)
            HStack(spacing: theme.spacing.medium) {
                content
            }
        }
        .padding(theme.spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(.background)
    }
}
