import NamusKitCore
import SwiftUI

/// A short note that shows for a few seconds at the bottom or the top of the screen and goes by itself: "Added to cart
/// · View", "Removed · Undo", or, at the top, something that arrived elsewhere in the app.
///
/// It's drawn on the theme's ``SurfaceRole/floatingControl`` surface, in its shape, the words in the theme's body type,
/// with an optional leading view, such as an ``Avatar``. Given an action and its words, it has a borderless button in
/// the accent at its trailing end, or under its words at accessibility text sizes, so they keep their width; given an
/// action alone, the whole toast is a button, such as one that opens what arrived. Its spacing, how wide it grows and
/// the action's tone come from ``ToastTokens``. It plays no haptic of its own: the action that shows it plays the
/// theme's, as `haptic(_:trigger:)` says.
///
/// Show it with `toast(item:edge:duration:content:)`, which slides it in from its edge in the theme's motion, or fades
/// it where motion is reduced, and takes it away after `duration`, twice as long while VoiceOver runs. People swipe it
/// back towards its edge to dismiss it sooner; the action dismisses it too.
///
/// ```swift
/// @State private var notice: Notice?
///
/// content
///     .toast(item: $notice) { notice in
///         Toast(notice.title, actionTitle: "Undo") { undo(notice) }
///     }
///
/// content
///     .toast(item: $arrival, edge: .top) { arrival in
///         Toast(arrival.title) { open(arrival) } leading: {
///             Avatar(arrival.sender, size: .small)
///         }
///     }
/// ```
///
/// VoiceOver announces a toast as it appears: its title, where the kit can read it (a string or a localized string
/// resource); a toast titled by a `LocalizedStringKey` or a `Text` has VoiceOver move to it instead. Its words offer
/// "Dismiss" among their actions, and its action is a button, which shows the theme's focus ring under a keyboard.
///
/// It writes to the log under "ui.toast": at notice when it's shown, at which edge and whether it has an action, and
/// when it's dismissed, with why: it timed out, was swiped away, its action ran, the app took it away or replaced it
/// with another; at info when a person uses its action; at debug how it was announced. Never its words.
///
/// Don't use it for something people must read or answer: that's a ``Banner`` or an alert. Don't put more than one
/// action on it.
///
/// - Made of: the app's words in a text role and an optional leading view, on the theme's floating control surface,
///   with a borderless `Button` for its action.
/// - Used by: `toast(item:edge:duration:content:)`, and an app's confirmations and in-app notices.
public struct Toast<Leading: View>: View {
    private let title: Text
    /// The title, where VoiceOver can speak it as an announcement.
    let spokenTitle: SpokenTitle?
    private let actionTitle: Text?
    private let action: (() -> Void)?
    private let leading: Leading
    /// What takes the toast away as its action runs or a person dismisses it by name: the view showing it gives it,
    /// through ``dismissing(through:)``; none for a toast drawn alone.
    private var dismissal: ToastDismissal?

    /// Creates a toast titled by a localized string from the app's main bundle, its action named by another.
    ///
    /// - Parameters:
    ///   - titleKey: What happened, in a few words.
    ///   - actionTitle: The action's words, such as "Undo"; nil makes the whole toast its action, if it has one.
    ///   - action: What the action does; nil for none.
    ///   - leading: A view before the words, such as an avatar. None by default.
    public init(
        _ titleKey: LocalizedStringKey,
        actionTitle: LocalizedStringKey? = nil,
        action: (() -> Void)? = nil,
        @ViewBuilder leading: () -> Leading = { EmptyView() }
    ) {
        self.init(
            title: Text(titleKey),
            spokenTitle: nil,
            actionTitle: actionTitle.map { Text($0) },
            action: action,
            leading: leading
        )
    }

    /// Creates a toast titled by a localized string resource, such as one from a package's own bundle, its action
    /// named by another.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        actionTitle: LocalizedStringResource? = nil,
        action: (() -> Void)? = nil,
        @ViewBuilder leading: () -> Leading = { EmptyView() }
    ) {
        self.init(
            title: Text(titleResource),
            spokenTitle: .resource(titleResource),
            actionTitle: actionTitle.map { Text($0) },
            action: action,
            leading: leading
        )
    }

    /// Creates a toast titled by a string shown as it is, its action named by another.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        actionTitle: Title? = nil,
        action: (() -> Void)? = nil,
        @ViewBuilder leading: () -> Leading = { EmptyView() }
    ) {
        self.init(
            title: Text(title),
            spokenTitle: .plain(String(title)),
            actionTitle: actionTitle.map { Text($0) },
            action: action,
            leading: leading
        )
    }

    /// Creates a toast titled by a `Text` you have formatted or styled, its action named by another.
    ///
    /// - Parameters:
    ///   - title: What happened, in a few words.
    ///   - actionTitle: The action's words, such as "Undo"; nil makes the whole toast its action, if it has one.
    ///   - action: What the action does; nil for none.
    ///   - leading: A view before the words, such as an avatar. None by default.
    public init(
        _ title: Text,
        actionTitle: Text? = nil,
        action: (() -> Void)? = nil,
        @ViewBuilder leading: () -> Leading = { EmptyView() }
    ) {
        self.init(title: title, spokenTitle: nil, actionTitle: actionTitle, action: action, leading: leading)
    }

    private init(
        title: Text,
        spokenTitle: SpokenTitle?,
        actionTitle: Text?,
        action: (() -> Void)?,
        @ViewBuilder leading: () -> Leading
    ) {
        self.title = title
        self.spokenTitle = spokenTitle
        self.actionTitle = actionTitle
        self.action = action
        self.leading = leading()
    }

    /// Whether the toast has an action.
    var hasAction: Bool {
        action != nil
    }

    /// This toast, which its action and its named "Dismiss" take away through `dismissal`: how
    /// `toast(item:edge:duration:content:)` reaches the toast it shows.
    func dismissing(through dismissal: ToastDismissal) -> Self {
        var toast = self
        toast.dismissal = dismissal
        return toast
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The toast.
    public var body: some View {
        let tokens = theme.components.toast
        let shape = theme.corners.shape(for: .floatingControl)
        let padding = TokenSafety.padding(
            (tokens.padding ?? theme.theme.sizes.controlPadding(.large)).scaled(by: theme.density.scale)
        )
        let layout = theme.sideBySideLayout(spacing: theme.spacing.medium, stackedSpacing: theme.spacing.small)
        Group {
            if let action, actionTitle == nil {
                Button {
                    ToastLook.act(events: ToastEvents(log: log), dismissal: dismissal, action: action)
                } label: {
                    words
                        .padding(.vertical, padding.vertical)
                        .padding(.horizontal, padding.horizontal)
                        .contentShape(shape)
                }
                .buttonStyle(MarkButtonStyle(focusShape: shape))
                .viewAccessibility(ToastLook.wholeAccessibility) { (_: ToastLook.DismissAction) in
                    dismissal?.dismiss(.accessibility)
                }
            } else {
                layout {
                    words
                        .viewAccessibility(ToastLook.wordsAccessibility) { (_: ToastLook.DismissAction) in
                            dismissal?.dismiss(.accessibility)
                        }
                    if let action, let actionTitle {
                        Button {
                            ToastLook.act(events: ToastEvents(log: log), dismissal: dismissal, action: action)
                        } label: {
                            actionTitle
                        }
                        .buttonStyle(MarkButtonStyle(focusShape: theme.corners.smallControl))
                        .textLook(.controlLabel(.subheadline))
                        .foregroundStyle(theme.palette[tokens.actionTone ?? .accent].text)
                    }
                }
                .padding(.vertical, padding.vertical)
                .padding(.horizontal, padding.horizontal)
                .viewAccessibility(ToastLook.accessibility)
            }
        }
        .frame(maxWidth: TokenSafety.length(tokens.maximumWidth ?? ToastTokens.standardMaximumWidth))
        .surface(SurfaceRequest(role: .floatingControl, isInteractive: action != nil), in: shape)
    }

    /// The leading view and the words.
    private var words: some View {
        HStack(spacing: theme.spacing.small) {
            leading
            title
                .textRole(.body)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// How a toast times out, follows a swipe and is announced, and what VoiceOver hears of it.
enum ToastLook {
    /// What VoiceOver hears of a toast with a button: a group whose words and button keep their own elements.
    static let accessibility = ViewAccessibility(element: .container)

    /// What VoiceOver hears of a toast's words: one element, offering "Dismiss" among its actions.
    static let wordsAccessibility = ViewAccessibility(element: .combined, actions: [dismissAction])

    /// What VoiceOver hears of a toast that's one button: its words, as the system reads a button, offering "Dismiss"
    /// among its actions, so VoiceOver, Voice Control and Full Keyboard Access take it away as a swipe does.
    static let wholeAccessibility = ViewAccessibility(element: .combined, actions: [dismissAction])

    /// "Dismiss": the named action that takes a toast away in place of the swipe.
    private static let dismissAction = ViewAccessibility.NamedAction(
        .kit(KitWords.dismiss),
        runs: DismissAction.dismiss
    )

    /// The one named action a toast's words offer.
    enum DismissAction: Hashable, Sendable {
        /// Take the toast away.
        case dismiss
    }

    /// How long a toast stays: `duration`, or twice as long while VoiceOver runs (`isVoiceOverRunning`), so it can be
    /// heard and reached; never below zero.
    static func duration(_ duration: Duration, isVoiceOverRunning: Bool) -> Duration {
        let shown = max(duration, .zero)
        return isVoiceOverRunning ? shown * 2 : shown
    }

    /// Waits `duration` on `stopwatch`: true once it has passed, false where the wait was cancelled, as it is when the
    /// toast goes or another replaces it first.
    static func expires(after duration: Duration, stopwatch: Stopwatch) async -> Bool {
        do {
            try await stopwatch.sleep(for: duration)
            return !Task.isCancelled
        } catch {
            return false
        }
    }

    /// Waits `duration` on `stopwatch`, then takes the toast away through `dismissal` for its time running out; a wait
    /// cancelled first, as when the toast goes or another replaces it, takes nothing away.
    @MainActor
    static func timeOut(after duration: Duration, stopwatch: Stopwatch, dismissal: ToastDismissal) async {
        if await expires(after: duration, stopwatch: stopwatch) {
            dismissal.dismiss(.timeout)
        }
    }

    /// How far a toast at `edge` moves for a drag of `translation` points: along with a drag back towards its edge,
    /// and not at all the other way.
    static func offset(following translation: CGFloat, edge: VerticalEdge) -> CGFloat {
        edge == .top ? min(translation, 0) : max(translation, 0)
    }

    /// Whether a drag of `translation` points dismisses a toast at `edge`: once it has moved back towards its edge by
    /// at least the platform's minimum tap area.
    static func dismisses(_ translation: CGFloat, edge: VerticalEdge) -> Bool {
        abs(offset(following: translation, edge: edge)) >= HitArea.minimumSize
    }

    /// How a toast is announced: by speaking `spokenTitle` where the kit could read the title, or else by moving
    /// VoiceOver to the toast.
    static func cue(spokenTitle: String?) -> Cue {
        spokenTitle.map(Cue.speak) ?? .moveFocus
    }

    /// How a toast is announced.
    enum Cue: Equatable {
        /// VoiceOver speaks these words and stays where it was.
        case speak(String)
        /// VoiceOver moves to the toast and reads it.
        case moveFocus
    }

    /// What the toast's action does: writes it to `events`, takes the toast away through `dismissal`, then runs
    /// `action`. The toast goes first, so an action that shows another toast, such as "Restored" after "Undo", keeps
    /// it.
    @MainActor
    static func act(events: ToastEvents, dismissal: ToastDismissal?, action: () -> Void) {
        events.actionTapped()
        dismissal?.dismiss(.action)
        action()
    }
}

/// What a toast writes to the log, under "ui.toast": shown, dismissed and why, its action used, and how it was
/// announced. Never its words.
struct ToastEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.toast"

    /// Events written to `log`, under the toast's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A toast showed at `edge`, with or without an action.
    func shown(edge: VerticalEdge, hasAction: Bool) {
        log.notice("shown edge=\(public: edge == .top ? "top" : "bottom") action=\(hasAction)")
    }

    /// The toast went, for `reason`.
    func dismissed(reason: ToastDismissal.Reason) {
        log.notice("dismissed reason=\(name: reason)")
    }

    /// A person used the toast's action.
    func actionTapped() {
        log.info("actionTapped")
    }

    /// The toast was announced to VoiceOver: by speaking its title (`spoken`), or by moving VoiceOver to it.
    func announced(spoken: Bool) {
        log.debug("announced spoken=\(spoken)")
    }
}

#Preview("Toast") {
    ThemesPreview {
        Toast(String("Added to cart"), actionTitle: String("View")) {}
        Toast(String("Ada sent a photo"), action: {}, leading: { Avatar("Ada Lovelace", size: .small) })
        Toast(String("Saved"))
            .frame(width: 240)
    }
}
