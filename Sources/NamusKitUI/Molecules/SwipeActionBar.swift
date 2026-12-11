import NamusKitCore
import SwiftUI

/// The row of round buttons under a card people swipe through, such as profiles or items: pass, undo, highlight and
/// like, and any of the app's own, each enabled or not, some with a count of how many are left.
///
/// Each button is the kit's floating ``IconButton``, on the theme's floating surface, in the tone of what it does: pass
/// and the app's own neutral, undo in the warning, highlight and boost in the accent, like in success. Pass and like
/// decide, so they're larger than the rest. A count, such as the highlights left today, shows as a ``Badge`` at the
/// button's corner, and only the app's real count: the kit never makes one up. Sizes and spacing come from
/// ``SwipeActionBarTokens``, and the buttons' own look from ``IconButtonTokens``. The buttons keep their row and grow
/// with Dynamic Type, as icon buttons do, as far as the row still fits the width it's offered; past that they stop
/// growing, at the largest text size that fits, down to the default size, and a long press shows a button large, as a
/// tab bar's items do. A tap plays the theme's haptic: a selection for undo and the app's own, an impact for the rest,
/// which act on the card.
///
/// ```swift
/// SwipeActionBar(actions: [
///     .init(.pass),
///     .init(.undo, isEnabled: canUndo),
///     .init(.highlight, count: highlightsLeft, isEnabled: highlightsLeft > 0),
///     .init(.like)
/// ]) { kind in
///     deck.perform(kind)
/// }
/// ```
///
/// VoiceOver reads each button by what it does, "Pass", "Undo", "Highlight", "Like" or "Boost" in the kit's words, or
/// the app's title for its own, with its count as its value, such as "3 left"; a disabled button reads as dimmed.
/// Voice Control answers to the same names, and each button shows the theme's focus ring under a keyboard. They're the
/// card's actions for people who can't swipe: give the card the same ones as accessibility actions too.
///
/// It writes to the log under "ui.swipe-action-bar": at info each button a person taps, by its kind, and at debug each
/// button the app enables or disables. An app's own kind is written by its identifier, redacted. The buttons write
/// their taps under "ui.icon-button" too.
///
/// Don't use it for actions on something people don't swipe through: that's a toolbar of icon buttons. Don't add more
/// than five buttons: more no longer fit a narrow phone, even at the default text size.
///
/// - Made of: an ``IconButton`` for each action, floating, with a ``Badge`` of its count.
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

    /// One button of the bar: what it does, whether people can use it now, and how many are left, if the app counts
    /// them.
    public struct Action: Sendable, Hashable, Identifiable {
        /// What the button does.
        public var kind: Kind
        /// How many are left, such as the highlights left today; nil where the app doesn't count them.
        public var count: Int?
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
        ///   - count: How many are left; nil where the app doesn't count them.
        ///   - isEnabled: Whether people can use the button now; true by default.
        public init(_ kind: Kind, count: Int? = nil, isEnabled: Bool = true) {
            self.kind = kind
            self.count = count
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

    /// The bar: its buttons as large as the text asks, or, where that doesn't fit, as large as fits.
    public var body: some View {
        let tokens = theme.components.swipeActionBar
        ViewThatFits(in: .horizontal) {
            buttons(tokens: tokens)
            buttons(tokens: tokens)
                .dynamicTypeSize(...SwipeActionBarLook.largerTextSizeLimit)
            buttons(tokens: tokens)
                .dynamicTypeSize(...SwipeActionBarLook.smallerTextSizeLimit)
        }
        .viewAccessibility(SwipeActionBarLook.accessibility)
        .onChange(of: SwipeActionBarLook.enabled(actions)) { previous, enabled in
            let events = SwipeActionBarEvents(log: log)
            for change in SwipeActionBarLook.changes(from: previous, to: enabled) {
                events.enabledChanged(change.kind, isEnabled: change.isEnabled)
            }
        }
    }

    /// The buttons in a row, the tokens' space between them.
    private func buttons(tokens: SwipeActionBarTokens) -> some View {
        HStack(spacing: TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.large)) {
            ForEach(actions) { action in
                SwipeActionButton(action: action, tokens: tokens) {
                    SwipeActionBarLook.tap(action.kind, events: SwipeActionBarEvents(log: log), perform: perform)
                }
            }
        }
    }
}

/// One button of a swipe action bar: a floating icon button in its kind's tone, its count at its corner, playing its
/// kind's haptic on each tap.
private struct SwipeActionButton: View {
    let action: SwipeActionBar.Action
    let tokens: SwipeActionBarTokens
    let tap: () -> Void

    @State private var taps = 0

    var body: some View {
        let kind = action.kind
        IconButton(
            title: SwipeActionBarLook.title(of: kind),
            systemImage: SwipeActionBarLook.symbol(of: kind),
            style: .floating(tint: SwipeActionBarLook.tone(of: kind)),
            role: nil
        ) {
            taps += 1
            tap()
        }
        .controlSize(SwipeActionBarLook.controlSize(of: kind, tokens: tokens))
        .haptic(SwipeActionBarLook.haptic(of: kind), trigger: taps)
        .disabled(!action.isEnabled)
        .overlay(alignment: .topTrailing) {
            if let count = action.count {
                Badge(count: count, tone: SwipeActionBarLook.tone(of: kind) ?? .accent)
                    .viewAccessibility(.hidden)
            }
        }
        .viewAccessibility(SwipeActionBarLook.buttonAccessibility(count: action.count))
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

    /// What VoiceOver hears of a button besides its name: its count as its value, such as "3 left"; nothing more for a
    /// button with no count. A long press at the largest text sizes shows the button large, since the bar may stop it
    /// growing with the text.
    static func buttonAccessibility(count: Int?) -> ViewAccessibility {
        var accessibility = count.map { count in
            ViewAccessibility(element: .combined, value: .kit(leftWords(max(count, 0))))
        } ?? ViewAccessibility()
        accessibility.showsLargeContentViewer = true
        return accessibility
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

    /// "3 left": how many of a button's actions are left, in the form the language gives that number.
    static func leftWords(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) left",
            bundle: #bundle,
            comment: """
                VoiceOver's value for a button under a card people swipe through, such as Highlight, that people can \
                use a limited number of times: how many uses are left, such as 3 left. The one form is for a single \
                use.
                """
        )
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
        case .pass:
            Text("Pass", bundle: #bundle, comment: "The name of a button under a profile or item card: not interested.")
        case .undo:
            Text(
                "Undo",
                bundle: #bundle,
                comment: "The name of a button under a profile or item card: brings back the card passed or liked last."
            )
        case .highlight:
            Text(
                "Highlight",
                bundle: #bundle,
                comment: "The name of a button under a profile card: likes it with more weight, such as a super like."
            )
        case .like:
            Text("Like", bundle: #bundle, comment: "The name of a button under a profile or item card: likes it.")
        case .boost:
            Text(
                "Boost",
                bundle: #bundle,
                comment: "The name of a button under profile cards: shows the person's own profile to more people."
            )
        case .custom(_, _, let title):
            title
        }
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

/// What a swipe action bar writes to the log, under "ui.swipe-action-bar": each button a person taps and each button
/// the app enables or disables, by kind; an app's own by its identifier, redacted.
struct SwipeActionBarEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.swipe-action-bar"

    /// Events written to `log`, under the bar's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the button of `kind`.
    func tapped(_ kind: SwipeActionBar.Kind) {
        if case .custom(let id, _, _) = kind {
            log.info("actionTapped kind=custom id=\(redacted: id)")
        } else {
            log.info("actionTapped kind=\(public: SwipeActionBarLook.name(of: kind))")
        }
    }

    /// The app enabled or disabled the button of `kind`.
    func enabledChanged(_ kind: SwipeActionBar.Kind, isEnabled: Bool) {
        if case .custom(let id, _, _) = kind {
            log.debug("enabled kind=custom id=\(redacted: id) isEnabled=\(isEnabled)")
        } else {
            log.debug("enabled kind=\(public: SwipeActionBarLook.name(of: kind)) isEnabled=\(isEnabled)")
        }
    }
}

#Preview("Swipe action bar") {
    ThemesPreview {
        SwipeActionBar(actions: [
            .init(.pass),
            .init(.undo, isEnabled: false),
            .init(.highlight, count: 3),
            .init(.like)
        ]) { _ in }
        SwipeActionBar(actions: [.init(.pass), .init(.boost, count: 1), .init(.like)]) { _ in }
    }
}
