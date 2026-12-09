import NamusKitCore
import SwiftUI

/// A component drawn in each built-in theme, light and dark side by side, for the components' own previews: every
/// family is checked where the component is written. The kit's entries, every level of them, go to the system log,
/// where Xcode's console shows them.
///
/// ```swift
/// #Preview {
///     EveryThemePreview {
///         StockStatusText(.limited(remaining: 3))
///     }
/// }
/// ```
struct EveryThemePreview<Content: View>: View {
    private let content: Content

    /// Draws `content` in every built-in theme.
    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    @State private var log = Log(
        category: "ui",
        sink: SystemLogSink(subsystem: "NamusKitUI", privacy: .public),
        minimumLevel: .debug
    )

    var body: some View {
        ScrollView {
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(PreviewTheme.allCases) { family in
                    GridRow {
                        cell(family, colorScheme: .light)
                        cell(family, colorScheme: .dark)
                    }
                }
            }
        }
        .log(log)
    }

    private func cell(_ family: PreviewTheme, colorScheme: ColorScheme) -> some View {
        PreviewCell(name: family.name) {
            content
        }
        .theme(family.theme)
        .environment(\.colorScheme, colorScheme)
    }
}

/// One theme's cell: its name over the component, on the theme's background.
private struct PreviewCell<Content: View>: View {
    let name: String
    @ViewBuilder let content: Content

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            Text(verbatim: name)
                .textRole(.caption)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(theme.spacing.large)
        .surface(.background)
    }
}

/// The built-in themes, by name, in the order the previews show them.
private enum PreviewTheme: String, CaseIterable, Identifiable {
    case glass
    case solid
    case elevated
    case outlined
    case immersive
    case highContrast

    var id: Self {
        self
    }

    /// The name shown over the cell.
    var name: String {
        rawValue
    }

    /// The theme, in the system's colours.
    var theme: Theme {
        switch self {
        case .glass: .glass
        case .solid: .solid
        case .elevated: .elevated
        case .outlined: .outlined
        case .immersive: .immersive
        case .highContrast: .highContrast
        }
    }
}
