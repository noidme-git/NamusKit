import SwiftUI

/// The app's line where content would be, in the quieter text colour: what's there when it's empty, or what went
/// wrong, with Try Again at its trailing edge where the app can load again, under the line at accessibility text
/// sizes.
///
/// The words run to the line's edges, so it keeps the theme's text-mark room around them. VoiceOver reads the words,
/// then Try Again as a button; activating it, as VoiceOver, Voice Control and Full Keyboard Access do, runs the same
/// `onRetry` as a tap. It writes nothing to the log: the view that shows it writes a failure shown and Try Again under
/// its own category.
///
/// - Made of: the app's words in a text role and a ``TextButtonStyle`` button, side by side as the theme lays them out.
/// - Used by: ``Shelf``, under its title, and ``RailSplit``, in its pane.
struct ContentLine: View {
    let words: Text
    let onRetry: (() -> Void)?
    /// VoiceOver's focus on the words, where the view showing the line moves it; nil for the line's own.
    let wordsFocus: AccessibilityFocusState<Bool>.Binding?

    /// The app's `words`, with Try Again running `onRetry` where there is one. Given `wordsFocus`, VoiceOver's focus on
    /// the words is the view around the line's, which moves it there, as a rail split does as a person's choice shows.
    init(_ words: Text, onRetry: (() -> Void)? = nil, wordsFocus: AccessibilityFocusState<Bool>.Binding? = nil) {
        self.words = words
        self.onRetry = onRetry
        self.wordsFocus = wordsFocus
    }

    @Environment(\.resolvedTheme) private var theme
    @AccessibilityFocusState private var isWordsFocused: Bool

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
                .accessibilityFocused(wordsFocus ?? $isWordsFocused)
            if let onRetry {
                Button(action: onRetry) {
                    Text(KitWords.tryAgain)
                }
                .buttonStyle(TextButtonStyle())
                .viewAccessibility(ContentLineLook.retryAccessibility) { (_: ContentLineLook.Action) in
                    onRetry()
                }
            }
        }
        .textMarkRoom()
    }
}

/// What VoiceOver and Voice Control know a content line's Try Again by besides its words.
enum ContentLineLook {
    /// Try Again: activating it, as VoiceOver's double tap, Voice Control's "Tap" and Full Keyboard Access do, runs
    /// ``Action/retry``, the button's own tap, so the view showing the line writes and runs it alike.
    static let retryAccessibility = ViewAccessibility(activation: ViewAccessibility.ActionValue(Action.retry))

    /// What activating a content line's Try Again asks for.
    enum Action: Hashable, Sendable {
        /// Load again, as a tap does.
        case retry
    }
}
