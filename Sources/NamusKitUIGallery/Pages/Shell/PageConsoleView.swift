import NamusKitCore
import NamusKitUI
import SwiftUI

/// The shell's log console, in its sheet: the lowest level to show, a button that clears the console, then every
/// entry written below the shell from that level up, oldest first.
///
/// Each entry reads as one element: its level and category in words, never told apart by colour alone, then its
/// message. The console follows its sink while it's shown, so entries arrive as they're written.
struct PageConsoleView: View {
    @Bindable var console: PageConsole

    var body: some View {
        List {
            Section {
                Picker(String("Lowest level"), selection: $console.minimumLevel) {
                    ForEach(LogLevel.allCases, id: \.self) { level in
                        Text(verbatim: "\(level)")
                            .tag(level)
                    }
                }
                Button(String("Clear"), role: .destructive) {
                    console.clear()
                }
            }
            Section {
                ForEach(console.shown) { line in
                    PageConsoleRow(entry: line.entry)
                }
            } header: {
                Text(verbatim: "Log")
            }
        }
        .task {
            await console.follow()
        }
    }
}

/// One entry of the console: its level and category, then its message.
private struct PageConsoleRow: View {
    let entry: LogEntry

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
            Text(verbatim: "\(entry.level) · \(entry.category)")
                .textRole(.caption)
            Text(verbatim: entry.message)
                .textRole(.body)
        }
        .viewAccessibility(ViewAccessibility(element: .combined))
    }
}
