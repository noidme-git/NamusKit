import NamusKitCore
import SwiftUI

extension SearchField {
    /// Creates a search field whose prompts take turns while it's empty, such as a shop's "Search for milk", then
    /// "Search for bread".
    ///
    /// ```swift
    /// SearchField(text: $query, prompts: suggestions.map { Text("Search for \($0)") })
    /// ```
    ///
    /// The prompts change every `interval`, a slow cross-fade apart, from the first as the field appears. They stay on
    /// the first while the field is focused, under Reduce Motion or where the theme's motion is reduced, and while
    /// VoiceOver runs; VoiceOver reads only the first, as the field's name. One prompt is shown as a plain field shows
    /// it, and none reads "Search".
    ///
    /// - Parameters:
    ///   - text: The words people type.
    ///   - prompts: What the field searches, in the order they take turns, such as the app's suggestions.
    ///   - interval: How long each prompt shows; four seconds by default, and never under one.
    ///   - isSubmitting: Whether the app is searching for what was submitted; false by default.
    ///   - isFocused: The app's focus for the field, which puts the keyboard in it when set and says whether it's
    ///     there; nil, the default, for the field's own.
    ///   - accessories: The app's buttons after the clear button, such as a microphone; at most two show. None by
    ///     default.
    ///   - onSubmit: What submitting the words does.
    public init(
        text: Binding<String>,
        prompts: [Text],
        interval: Duration = .seconds(4),
        isSubmitting: Bool = false,
        isFocused: FocusState<Bool>.Binding? = nil,
        accessories: [Accessory] = [],
        onSubmit: @escaping () -> Void = {}
    ) {
        self.init(
            SearchFieldLook.spokenPrompt(prompts),
            text: text,
            isSubmitting: isSubmitting,
            isFocused: isFocused,
            accessories: accessories,
            onSubmit: onSubmit
        )
        rotation = SearchFieldRotation(prompts: prompts, interval: interval)
    }
}

/// A search field's prompts that take turns while it's empty: which shows when, as pure value code, so it's tested at
/// fixed dates.
struct SearchFieldRotation {
    /// The shortest time a prompt shows, so the prompts never flicker.
    static let shortestInterval = Duration.seconds(1)
    /// How early a turn may begin: a millisecond, so a timeline's moment a hair before a turn's, as adding seconds to a
    /// date can give, still counts as that turn.
    static let turnSlack: TimeInterval = 0.001

    /// The prompts, in the order they take turns; two at least.
    let prompts: [Text]
    /// How long each prompt shows.
    let interval: Duration
    /// The moment the turns are counted from: nil, as an app's field has, for the moment they start moving; a test
    /// sets one, to draw a later turn.
    var start: Date?

    /// Prompts that take turns every `interval`, at least ``shortestInterval``; nil for fewer than two, which don't.
    init?(prompts: [Text], interval: Duration) {
        guard prompts.count > 1 else { return nil }
        self.prompts = prompts
        self.interval = max(interval, Self.shortestInterval)
    }

    /// Whose turn it is at `date`, for prompts that started taking turns at `start`: the first until a turn has
    /// passed, then each in order, and the first again after the last.
    func index(at date: Date, since start: Date) -> Int {
        let elapsed = date.timeIntervalSince(start) + Self.turnSlack
        guard elapsed > 0 else { return 0 }
        let turns = Int((elapsed / (interval / .seconds(1))).rounded(.down))
        return turns % prompts.count
    }

    /// The prompt shown at `date`: the first while the prompts stay still (`isStill`), else the one whose turn it is.
    func shownIndex(at date: Date, since start: Date, isStill: Bool) -> Int {
        isStill ? 0 : index(at: date, since: start)
    }

    /// Whether the prompts stay on the first: while the field is focused (`isFocused`), where `motion` is reduced, as
    /// it is under Reduce Motion, and while VoiceOver runs, which reads the first.
    static func isStill(isFocused: Bool, motion: Theme.MotionStyle, isVoiceOverRunning: Bool) -> Bool {
        isFocused || motion.fadesTransitions || isVoiceOverRunning
    }
}

/// A search field's prompts over its empty text field, in the kit's prompt look, as ``SearchFieldPromptLine`` shows
/// them. VoiceOver skips them, since the text field reads the first prompt, and taps pass through them to the field.
struct SearchFieldRotatingPrompt: View {
    let rotation: SearchFieldRotation?
    /// Whether the field is empty, so a prompt shows.
    let isShown: Bool
    let isFocused: Bool

    var body: some View {
        if let rotation, isShown {
            SearchFieldPromptLine(prompt: rotation.prompts[0], rotation: rotation, isFocused: isFocused)
                .viewAccessibility(.hidden)
                .allowsHitTesting(false)
        }
    }
}

/// The one line that shows a search field's prompt, in the kit's prompt look, for the field and its button form alike:
/// `prompt` where there are no turns (`rotation` nil), else the first while the prompts stay still, as
/// ``SearchFieldRotation/isStill(isFocused:motion:isVoiceOverRunning:)`` says, and otherwise each in turn.
struct SearchFieldPromptLine: View {
    let prompt: Text
    let rotation: SearchFieldRotation?
    let isFocused: Bool

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverRunning

    var body: some View {
        if let rotation, !SearchFieldRotation.isStill(
            isFocused: isFocused,
            motion: theme.motion,
            isVoiceOverRunning: isVoiceOverRunning
        ) {
            SearchFieldPromptTurns(rotation: rotation, start: rotation.start ?? .now)
        } else {
            SearchFieldLook.prompt(rotation?.prompts[0] ?? prompt)
        }
    }
}

/// A search field's prompts taking turns, a slow cross-fade apart through the theme's motion. They start from the
/// first each time they start moving, as the field appears, empties or loses focus, since each time is a new view.
private struct SearchFieldPromptTurns: View {
    let rotation: SearchFieldRotation
    /// The moment the turns are counted from.
    @State private var start: Date

    init(rotation: SearchFieldRotation, start: Date) {
        self.rotation = rotation
        _start = State(initialValue: start)
    }

    var body: some View {
        TimelineView(.periodic(from: start, by: rotation.interval / .seconds(1))) { context in
            let index = rotation.index(at: context.date, since: start)
            ZStack(alignment: .leading) {
                SearchFieldLook.prompt(rotation.prompts[index])
                    .id(index)
                    .motionTransition(.opacity)
            }
            .motion(.emphasized, value: index)
        }
    }
}

extension SearchFieldLook {
    /// The prompt VoiceOver reads as the field's name, of `prompts`: the first, or "Search" where there's none.
    static func spokenPrompt(_ prompts: [Text]) -> Text {
        prompts.first ?? Text(KitWords.search)
    }

    /// The prompt the text field shows itself: `prompt`, unless prompts take turns (`rotation`), which the kit draws
    /// over the field; then an empty one, since a text field with none shows its name, the first prompt, under them.
    static func fieldPrompt(_ prompt: Text, rotation: SearchFieldRotation?) -> Text {
        rotation == nil ? prompt : Text(verbatim: "")
    }

    /// `prompt` as the kit draws it over a text field: in the prompt look, on one line.
    @MainActor
    static func prompt(_ prompt: Text) -> some View {
        prompt
            .textLook(promptLook)
            .lineLimit(1)
    }
}
