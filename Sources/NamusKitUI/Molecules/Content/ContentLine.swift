import SwiftUI

/// The app's line where content would be, in the quieter text colour: what's there when it's empty, or what went
/// wrong, with Try Again at its trailing edge where the app can load again, under the line at accessibility text
/// sizes.
///
/// The words run to the line's edges, so it keeps the theme's text-mark room around them. It writes nothing to the
/// log: the view that shows it writes a failure shown and Try Again under its own category.
///
/// - Made of: the app's words in a text role and a ``TextButtonStyle`` button, side by side as the theme lays them out.
/// - Used by: ``Shelf``, under its title, and ``RailSplit``, in its pane.
struct ContentLine: View {
    let words: Text
    let onRetry: (() -> Void)?

    /// The app's `words`, with Try Again running `onRetry` where there is one.
    init(_ words: Text, onRetry: (() -> Void)? = nil) {
        self.words = words
        self.onRetry = onRetry
    }

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let layout = theme.sideBySideLayout(
            alignment: .firstTextBaseline,
            spacing: theme.spacing.small,
            stackedSpacing: theme.spacing.xxSmall
        )
        layout {
            words
                .textRole(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let onRetry {
                Button(action: onRetry) {
                    Text(KitWords.tryAgain)
                }
                .buttonStyle(TextButtonStyle())
            }
        }
        .textMarkRoom()
    }
}
