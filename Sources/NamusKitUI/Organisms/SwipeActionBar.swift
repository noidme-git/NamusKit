import NamusKitCore
import SwiftUI

/// The row of round buttons under a card people swipe through, such as profiles or items: pass, undo, highlight and
/// like, boost and any of the app's own, each enabled or not, some with the allowance left, and a ring while a timed
/// effect, such as a boost, runs.
///
/// Each button is the kit's floating ``IconButton``, on the theme's floating surface, in the tone of what it does: pass
/// and the app's own neutral, undo in the warning, highlight and boost in the accent, like in success. Pass and like
/// decide, so they're larger than the rest. An allowance, such as the highlights left today, shows as a ``Badge`` at
/// the button's corner: how many are left, or an infinity symbol where they're unlimited, and only the app's real
/// ``Quota``: the kit never makes one up. While a timed effect runs, such as a boost for the next half hour, a progress
/// ring round the button shows how much of it is left, from the app's `effectProgress`: as wide as the button and the
/// tokens' gap on each side, at every size the button takes, and the button takes the ring's room in the row while it
/// shows. Sizes and spacing come from ``SwipeActionBarTokens``, and the buttons' own look from ``IconButtonTokens``.
/// The buttons keep their row and grow with Dynamic Type, as icon buttons do, as far as the row still fits the width
/// it's offered; past that they stop growing, at the largest text size that fits, down to the default size, then with
/// the theme's small space between them, and a long press shows a button large, as a tab bar's items do. A tap plays
/// the theme's haptic: a selection for undo and the app's own, an impact for the rest, which act on the card.
///
/// ```swift
/// SwipeActionBar(actions: [
///     .init(.pass),
///     .init(.undo, isEnabled: canUndo),
///     .init(.highlight, quota: .limited(remaining: highlightsLeft), isEnabled: highlightsLeft > 0),
///     .init(.like),
///     .init(.boost, quota: boosts, effectProgress: boost.shareLeft)
/// ]) { kind in
///     deck.perform(kind)
/// }
/// ```
///
/// VoiceOver reads each button by what it does, "Pass", "Undo", "Highlight", "Like" or "Boost" in the kit's words, or
/// the app's title for its own, with its allowance as its value, such as "3 left" or "Unlimited", and how much of a
/// timed effect is left after it, such as "40% left"; a disabled button reads as dimmed.
/// Voice Control answers to the same names, and each button shows the theme's focus ring under a keyboard. They're the
/// card's actions for people who can't swipe: give the card the same ones as accessibility actions too.
///
/// It writes to the log under "ui.swipe-action-bar": at info each button a person taps, by its kind, and at debug each
/// button the app enables or disables, and each change of a button's allowance, by its band: some left, none left or
/// unlimited, never the count. An app's own kind is written by its identifier, redacted. The buttons write their taps
/// under "ui.icon-button" too.
///
/// Don't use it for actions on something people don't swipe through: that's a toolbar of icon buttons. Don't add more
/// than five buttons: more no longer fit a narrow phone, even at the default text size.
///
/// - Made of: an ``IconButton`` for each action, floating, with a ``Badge`` of its allowance and a progress view in
///   ``RingProgressViewStyle`` while a timed effect runs.
/// - Used by: an app's card decks of profiles or items.
public struct SwipeActionBar: View {
    /// What a button of the bar does.
    public enum Kind: Sendable, Hashable {
        /// Pass on the card: not interested.
        case pass
        /// Bring back the card passed or liked last.
        case undo
        /// Like the card with more weight, such as a super like.
        case highlight
        /// Like the card.
        case like
        /// Show the person's own card to more people for a while.
        case boost
        /// One of the app's own, named by `title` and drawn as `systemImage`, and written to the log by `id`, redacted.
        case custom(id: String, systemImage: String, title: Text)

        /// Two kinds are the same when they're the same case, and two of the app's own when their identifiers are.
        public static func == (lhs: Kind, rhs: Kind) -> Bool {
            switch (lhs, rhs) {
            case (.pass, .pass), (.undo, .undo), (.highlight, .highlight), (.like, .like), (.boost, .boost): true
            case (.custom(let one, _, _), .custom(let other, _, _)): one == other
            default: false
            }
        }

        /// Hashes the case, and an app's own kind by its identifier.
        public func hash(into hasher: inout Hasher) {
            hasher.combine(SwipeActionBarLook.name(of: self))
            if case .custom(let id, _, _) = self {
                hasher.combine(id)
            }
        }
    }

    /// One button of the bar: what it does, whether people can use it now, how many are left, if the app counts
    /// them, and how much of a timed effect it started is left.
    public struct Action: Sendable, Hashable, Identifiable {
        /// What the button does.
        public var kind: Kind
        /// The allowance left, such as the highlights left today; nil where the app doesn't count them.
        public var quota: Quota?
        /// How much of a timed effect the button started is left, from 0 to 1, such as a boost's half hour, shown as
        /// a ring; nil while none runs.
        public var effectProgress: Double?
        /// Whether people can use the button now.
        public var isEnabled: Bool

        /// The button's identity: its kind.
        public var id: Kind {
            kind
        }

        /// Creates a button of the bar.
        ///
        /// - Parameters:
        ///   - kind: What the button does.
        ///   - quota: The allowance left; nil, the default, where the app doesn't count them.
        ///   - effectProgress: How much of a timed effect the button started is left, from 0 to 1; nil, the default,
        ///     while none runs.
        ///   - isEnabled: Whether people can use the button now; true by default.
        public init(_ kind: Kind, quota: Quota? = nil, effectProgress: Double? = nil, isEnabled: Bool = true) {
            self.kind = kind
            self.quota = quota
            self.effectProgress = effectProgress
            self.isEnabled = isEnabled
        }
    }

    private let actions: [Action]
    private let perform: (Kind) -> Void

    /// Creates the bar.
    ///
    /// - Parameters:
    ///   - actions: The buttons, in order from the leading edge.
    ///   - perform: What a tap on a button does, given its kind.
    public init(actions: [Action], perform: @escaping (Kind) -> Void) {
        self.actions = actions
        self.perform = perform
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The bar: its buttons as large as the text asks, or, where that doesn't fit, as large as fits; and where not
    /// even the default size fits, as with five buttons and a ring at the comfortable density, the theme's small space
    /// between them.
    public var body: some View {
        let tokens = theme.components.swipeActionBar
        let spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.large)
        ViewThatFits(in: .horizontal) {
            buttons(tokens: tokens, spacing: spacing)
            buttons(tokens: tokens, spacing: spacing)
                .dynamicTypeSize(...SwipeActionBarLook.largerTextSizeLimit)
            buttons(tokens: tokens, spacing: spacing)
                .dynamicTypeSize(...SwipeActionBarLook.smallerTextSizeLimit)
            buttons(tokens: tokens, spacing: min(spacing, theme.spacing.small))
                .dynamicTypeSize(...SwipeActionBarLook.smallerTextSizeLimit)
        }
        .viewAccessibility(SwipeActionBarLook.accessibility)
        .onChange(of: SwipeActionBarLook.enabled(actions)) { previous, enabled in
            let events = SwipeActionBarEvents(log: log)
            for change in SwipeActionBarLook.changes(from: previous, to: enabled) {
                events.enabledChanged(change.kind, isEnabled: change.isEnabled)
            }
        }
        .onChange(of: SwipeActionBarLook.quotaBands(actions)) { previous, bands in
            let events = SwipeActionBarEvents(log: log)
            for change in SwipeActionBarLook.changes(from: previous, to: bands) {
                events.quotaChanged(change.kind, band: change.band)
            }
        }
    }

    /// The buttons in a row, `spacing` between them.
    private func buttons(tokens: SwipeActionBarTokens, spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            ForEach(actions) { action in
                SwipeActionButton(action: action, tokens: tokens) {
                    SwipeActionBarLook.tap(action.kind, events: SwipeActionBarEvents(log: log), perform: perform)
                }
            }
        }
    }
}

/// What a swipe action bar's buttons show, what VoiceOver hears of them, and what a tap does.
enum SwipeActionBarLook {
    /// What VoiceOver hears of the bar: a group whose buttons keep their own names.
    static let accessibility = ViewAccessibility(element: .container)

    /// The largest text size the buttons grow to where those the text asks for don't fit the bar's width: the largest
    /// size before the accessibility sizes.
    static let largerTextSizeLimit = DynamicTypeSize.xxxLarge
    /// The text size the buttons draw at where not even ``largerTextSizeLimit`` fits: the default, at which five
    /// buttons fit a narrow phone.
    static let smallerTextSizeLimit = DynamicTypeSize.large

    /// What VoiceOver hears of a button besides its name: its allowance as its value, such as "3 left" or
    /// "Unlimited", then how much of a timed effect is left, such as "40% left"; nothing more for a button with
    /// neither. A long press at the largest text sizes shows the button large, since the bar may stop it growing with
    /// the text.
    static func buttonAccessibility(quota: Quota?, effectProgress: Double?) -> ViewAccessibility {
        let allowance = quota.map { quota in quota.shownRemaining.map { KitWords.left($0) } ?? KitWords.unlimited }
        let effect = effectProgress.map(effectLeftWords)
        let value: ViewAccessibility.Words? = switch (allowance, effect) {
        case (let allowance?, let effect?):
            SpokenList.joined([Text(allowance), effect]).map { .given($0) }
        case (let allowance?, nil):
            .kit(allowance)
        case (nil, let effect?):
            .given(effect)
        case (nil, nil):
            nil
        }
        var accessibility = value.map { ViewAccessibility(element: .combined, value: $0) } ?? ViewAccessibility()
        accessibility.showsLargeContentViewer = true
        return accessibility
    }

    /// "40% left": how much of a timed effect, such as a boost, is left, as a whole percentage rounded down, in the
    /// locale of the view that reads it.
    static func effectLeftWords(_ progress: Double) -> Text {
        Text(
            "\(PercentReading.spokenText(progress)) left",
            bundle: #bundle,
            comment: """
                VoiceOver's value for a button under a card people swipe through, such as Boost, while what it started \
                runs for a while: how much of that time is left, as a percentage, such as 40% left.
                """
        )
    }

    /// The width of the ring round a button `metrics` draws while a timed effect runs: the button, the tokens' gap on
    /// each side, and the ring's thickness, so the ring's inside clears the button at every size it takes.
    static func ringSide(
        around metrics: IconButtonMetrics,
        tokens: SwipeActionBarTokens,
        in theme: ResolvedTheme
    ) -> CGFloat {
        RingMetrics.side(enclosing: metrics.diameter, gap: tokens.ringGap(in: theme))
    }

    /// The room a button keeps round it for its `ring`, on each side: what the ring reaches past the button, or none
    /// while no ring shows.
    static func ringRoom(ring: CGFloat?, button metrics: IconButtonMetrics) -> CGFloat {
        ring.map { max(($0 - metrics.diameter) / 2, 0) } ?? 0
    }

    /// The theme's haptic a tap on the kind's button plays: a selection for undo and the app's own, which only change
    /// what's shown or do the app's thing, and an impact for pass, like, highlight and boost, which act on the card as
    /// a swipe past its threshold does.
    static func haptic(of kind: SwipeActionBar.Kind) -> Theme.HapticEvent {
        switch kind {
        case .undo, .custom: .selection
        case .pass, .like, .highlight, .boost: .impact
        }
    }

    /// The kind's name, as the log writes it: "pass", "undo", "highlight", "like", "boost" or "custom".
    static func name(of kind: SwipeActionBar.Kind) -> String {
        switch kind {
        case .pass: "pass"
        case .undo: "undo"
        case .highlight: "highlight"
        case .like: "like"
        case .boost: "boost"
        case .custom: "custom"
        }
    }

    /// The kind's button name: the kit's words, or the app's title for its own.
    static func title(of kind: SwipeActionBar.Kind) -> Text {
        switch kind {
        case .pass: Text(passWords)
        case .undo: Text(undoWords)
        case .highlight: Text(highlightWords)
        case .like: Text(KitWords.like)
        case .boost: Text(boostWords)
        case .custom(_, _, let title): title
        }
    }

    /// The kit's words for `kind`, its button's name, which a deck also announces once VoiceOver's action by that name
    /// ran; nil for the app's own kind, whose title only the app can say.
    static func words(of kind: SwipeActionBar.Kind) -> LocalizedStringResource? {
        switch kind {
        case .pass: passWords
        case .undo: undoWords
        case .highlight: highlightWords
        case .like: KitWords.like
        case .boost: boostWords
        case .custom: nil
        }
    }

    /// "Pass": not interested in the card.
    private static var passWords: LocalizedStringResource {
        LocalizedStringResource(
            "Pass",
            bundle: #bundle,
            comment: "The name of a button under a profile or item card: not interested."
        )
    }

    /// "Undo": brings back the card swiped last.
    private static var undoWords: LocalizedStringResource {
        LocalizedStringResource(
            "Undo",
            bundle: #bundle,
            comment: "The name of a button under a profile or item card: brings back the card passed or liked last."
        )
    }

    /// "Highlight": likes the card with more weight.
    private static var highlightWords: LocalizedStringResource {
        LocalizedStringResource(
            "Highlight",
            bundle: #bundle,
            comment: "The name of a button under a profile card: likes it with more weight, such as a super like."
        )
    }

    /// "Boost": shows the person's own profile to more people.
    private static var boostWords: LocalizedStringResource {
        LocalizedStringResource(
            "Boost",
            bundle: #bundle,
            comment: "The name of a button under profile cards: shows the person's own profile to more people."
        )
    }

    /// The kind's symbol.
    static func symbol(of kind: SwipeActionBar.Kind) -> String {
        switch kind {
        case .pass: "xmark"
        case .undo: "arrow.uturn.backward"
        case .highlight: "star.fill"
        case .like: "heart.fill"
        case .boost: "bolt.fill"
        case .custom(_, let systemImage, _): systemImage
        }
    }

    /// The tone the kind's button is tinted in: none for pass and the app's own, which are neutral.
    static func tone(of kind: SwipeActionBar.Kind) -> Tone? {
        switch kind {
        case .pass, .custom: nil
        case .undo: .warning
        case .highlight, .boost: .accent
        case .like: .success
        }
    }

    /// The control size of the kind's button: the emphasized size for pass and like, which decide, the regular one for
    /// the rest; large and regular unless the tokens give others.
    static func controlSize(of kind: SwipeActionBar.Kind, tokens: SwipeActionBarTokens) -> ControlSize {
        switch kind {
        case .pass, .like: tokens.emphasizedControlSize ?? .large
        case .undo, .highlight, .boost, .custom: tokens.controlSize ?? .regular
        }
    }

    /// Whether each button is enabled, by kind, in order: what the bar watches to write the app's changes.
    static func enabled(_ actions: [SwipeActionBar.Action]) -> [EnabledState] {
        actions.map { EnabledState(kind: $0.kind, isEnabled: $0.isEnabled) }
    }

    /// Whether one button is enabled.
    struct EnabledState: Equatable {
        let kind: SwipeActionBar.Kind
        let isEnabled: Bool
    }

    /// The buttons whose enabled state differs in `enabled` from `previous`, and the buttons added; none for buttons
    /// removed.
    static func changes(from previous: [EnabledState], to enabled: [EnabledState]) -> [EnabledState] {
        let before = Dictionary(previous.map { ($0.kind, $0.isEnabled) }) { first, _ in first }
        return enabled.filter { before[$0.kind] != $0.isEnabled }
    }

    /// What a tap does: writes it to `events`, by the button's kind, then runs `perform`.
    static func tap(_ kind: SwipeActionBar.Kind, events: SwipeActionBarEvents, perform: (SwipeActionBar.Kind) -> Void) {
        events.tapped(kind)
        perform(kind)
    }
}

#Preview("Swipe action bar") {
    ThemesPreview {
        SwipeActionBar(actions: [
            .init(.pass),
            .init(.undo, isEnabled: false),
            .init(.highlight, quota: .limited(remaining: 3)),
            .init(.like)
        ]) { _ in }
        SwipeActionBar(actions: [
            .init(.pass),
            .init(.boost, quota: .unlimited, effectProgress: 0.4),
            .init(.like)
        ]) { _ in }
    }
}
