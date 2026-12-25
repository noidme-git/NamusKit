import NamusKitCore
import SwiftUI

/// A bar that finds words in one conversation or one page and steps through what it finds: a search field, which of
/// the matches is shown, "2 of 12", and buttons to the match before and the match after.
///
/// The app searches, as the words change, and passes how many matches there are and which one it shows, counted from 0
/// in the order they're read, first to last, or no count while it's still searching; it moves to the one before or
/// after when asked. The bar shows the position, "No results" where words find nothing, and nothing while the field is
/// empty or the app searches. Return goes to the next match, as the down button does, and a hardware keyboard's
/// Command-G and Shift-Command-G step through them too. At the first match the up button turns off, and at the last
/// the down one; with no matches, or while the app searches, both. Where the app gives its own focus, `isFocused`, it
/// can put the keyboard in the field as the bar opens.
///
/// ```swift
/// @FocusState private var isFinding: Bool
///
/// FindBar(text: $query, current: shown, total: matches?.count, isFocused: $isFinding) {
///     shown -= 1
/// } onNext: {
///     shown += 1
/// }
/// .onAppear { isFinding = true }
/// ```
///
/// - States: no words; searching; words with no matches; matches, at the first, between, or at the last.
/// - Interactions: typing; the up and down buttons, Return, and the keyboard's shortcuts.
///
/// VoiceOver reads the search field, then where it stands, "Result 2 of 12" or "No results", then the buttons,
/// "Previous Result" and "Next Result", which it reads dimmed where there's no match that way. It announces where it
/// stands without the person moving there: a step at once; what the words found once typing has rested for a second,
/// on the view's clock, so a person who types hears the count the words settled on, not one for each key; and Return
/// at once, where there's no match after to go to. At accessibility text sizes the position and the buttons go under
/// the field, and where they don't fit side by side there, the position goes on a line of its own above the buttons.
/// The bar sits on the theme's bar surface, with the theme's spacing, and every part starts at the leading edge, so it
/// mirrors in right-to-left languages; the up and down symbols don't turn.
///
/// It writes to the log under "ui.find-bar": at debug, how many matches there are in bands, `none`, `one`, `few` up to
/// 9, or `many`, or `searching` while the app hasn't counted them, as it appears and as that changes; at info, each
/// step, with how it was asked for. Never the words or what they found. Its field and buttons write their own.
///
/// Don't use it to search a whole app or a long list: that's SwiftUI's `searchable` or a ``SearchField`` above the
/// list, which narrows it rather than stepping through it.
///
/// - Made of: a ``SearchField``, the position in a text role, and two borderless ``IconButton``s, on the bar
///   `surface(_:)`.
/// - Used by: an app's conversations, documents and pages.
public struct FindBar: View {
    private let text: Binding<String>
    private let current: Int
    private let total: Int?
    private let prompt: Text?
    private let isFocused: FocusState<Bool>.Binding?
    private let onPrevious: () -> Void
    private let onNext: () -> Void

    /// Creates a find bar.
    ///
    /// - Parameters:
    ///   - text: The words people type, which the app finds.
    ///   - current: Which match the app shows, from 0, in the order they're read. Ignored while there are none.
    ///   - total: How many matches there are; nil while the app is still searching, when the bar shows and says
    ///     nothing of where it stands.
    ///   - prompt: What the field shows until people type; nil, the default, for "Find".
    ///   - isFocused: The app's focus for the field, which puts the keyboard in it when set, as the bar opens; nil,
    ///     the default, for the field's own.
    ///   - onPrevious: What the up button does: show the match before `current`.
    ///   - onNext: What the down button and Return do: show the match after `current`.
    public init(
        text: Binding<String>,
        current: Int,
        total: Int?,
        prompt: Text? = nil,
        isFocused: FocusState<Bool>.Binding? = nil,
        onPrevious: @escaping () -> Void,
        onNext: @escaping () -> Void
    ) {
        self.text = text
        self.current = current
        self.total = total
        self.prompt = prompt
        self.isFocused = isFocused
        self.onPrevious = onPrevious
        self.onNext = onNext
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @Environment(\.viewClock) private var clock
    @EnvironmentLog private var log
    /// Where the bar stands, to announce once typing rests: set by each change that isn't a step, cleared as it's
    /// announced.
    @State private var awaited: FindBarLook.Position?

    /// The bar.
    public var body: some View {
        let position = FindBarLook.Position(current: current, total: total, hasWords: !text.wrappedValue.isEmpty)
        let search = FindBarLook.Search(words: text.wrappedValue, position: position)
        let events = FindBarEvents(log: log)
        let spacing = theme.spacing.small
        let layout = theme.sideBySideLayout(spacing: spacing, stackedSpacing: spacing)
        layout {
            SearchField(prompt ?? Text(FindBarLook.promptWords), text: text, isFocused: isFocused) {
                FindBarLook.submit(position, events: events, onNext: onNext) { stands in
                    if announce(stands) {
                        awaited = nil
                    }
                }
            }
            if theme.stacksContent {
                // Under the field, the position beside the buttons where both fit, else above them on its own line.
                ViewThatFits(in: .horizontal) {
                    positionBesideButtons(position, events: events, spacing: spacing)
                    VStack(alignment: .leading, spacing: spacing) {
                        positionWords(position)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: spacing) {
                            Spacer(minLength: 0)
                            buttons(position, events: events)
                        }
                    }
                }
            } else {
                // On the field's row, which narrows to leave them their room.
                positionBesideButtons(position, events: events, spacing: spacing)
            }
        }
        .padding(spacing)
        .surface(.bar)
        .logsShowing(FindBarLook.MatchBand(position.total), as: FindBarEvents.self)
        .onChange(of: search) { old, new in
            if FindBarLook.isStep(from: old, to: new) {
                awaited = nil
                announce(new.position)
            } else {
                awaited = new.position
            }
        }
        .task(id: search) {
            guard awaited != nil, await FindBarLook.settles(stopwatch: clock.stopwatch()), let settled = awaited else {
                return
            }
            awaited = nil
            announce(settled)
        }
    }

    /// Where the bar stands at `position`, as "2 of 12" or "No results", and nothing while there's nothing to say.
    @ViewBuilder
    private func positionWords(_ position: FindBarLook.Position) -> some View {
        if let words = FindBarLook.shownWords(position) {
            Text(words)
                .textLook(FindBarLook.positionLook)
                .viewAccessibility(FindBarLook.positionAccessibility(position))
        }
    }

    /// The position on one line, then the buttons: the buttons at the trailing edge where they're under the field.
    private func positionBesideButtons(
        _ position: FindBarLook.Position,
        events: FindBarEvents,
        spacing: CGFloat
    ) -> some View {
        HStack(spacing: spacing) {
            positionWords(position)
                .fixedSize()
            if theme.stacksContent {
                Spacer(minLength: 0)
            }
            buttons(position, events: events)
        }
    }

    /// The buttons to the match before and the match after `position`, each off where there's none that way.
    @ViewBuilder
    private func buttons(_ position: FindBarLook.Position, events: FindBarEvents) -> some View {
        IconButton(Text(FindBarLook.previousWords), systemImage: FindBarLook.previousSymbol) {
            FindBarLook.previous(position, events: events, onPrevious: onPrevious)
        }
        .disabled(!position.hasPrevious)
        .keyboardShortcut("g", modifiers: [.command, .shift])
        IconButton(Text(FindBarLook.nextWords), systemImage: FindBarLook.nextSymbol) {
            FindBarLook.next(position, source: .button, events: events, onNext: onNext)
        }
        .disabled(!position.hasNext)
        .keyboardShortcut("g", modifiers: .command)
    }

    /// Announces where the bar stands at `position`, in the reader's language: true where it said anything.
    @discardableResult
    private func announce(_ position: FindBarLook.Position) -> Bool {
        FindBarLook.announce(position, locale: locale, announcer: announcer)
    }
}

#Preview("Find bar") {
    ThemesPreview {
        FindBar(text: .constant("station"), current: 1, total: 12) {} onNext: {}
            .frame(width: 360)
        FindBar(text: .constant("platform"), current: 0, total: 0) {} onNext: {}
            .frame(width: 360)
        FindBar(text: .constant(""), current: 0, total: 0) {} onNext: {}
            .frame(width: 360)
    }
}
