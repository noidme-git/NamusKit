import NamusKitCore
import SwiftUI

/// A short note that shows for a few seconds at the bottom or the top of the screen and goes by itself: "Added to cart
/// · View", "Removed · Undo", or, at the top, something that arrived elsewhere in the app.
///
/// It's drawn on the theme's ``SurfaceRole/floatingControl`` surface, in its shape, the words in the theme's body
/// type, with an optional leading view, such as an ``Avatar``. Given an action and its words, it has a borderless button
/// at its trailing end in the accent; given an action alone, the whole toast is a button, such as one that opens what
/// arrived. Its spacing and the action's tone come from ``ToastTokens``.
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
///         Toast(notice.title, actionTitle: Text("Undo")) { undo(notice) }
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

    /// Creates a toast titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What happened, in a few words.
    ///   - actionTitle: The action's words, such as "Undo"; nil makes the whole toast its action, if it has one.
    ///   - action: What the action does; nil for none.
    ///   - leading: A view before the words, such as an avatar. None by default.
    public init(
        _ titleKey: LocalizedStringKey,
        actionTitle: Text? = nil,
        action: (() -> Void)? = nil,
        @ViewBuilder leading: () -> Leading = { EmptyView() }
    ) {
        self.init(title: Text(titleKey), spokenTitle: nil, actionTitle: actionTitle, action: action, leading: leading)
    }

    /// Creates a toast titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        actionTitle: Text? = nil,
        action: (() -> Void)? = nil,
        @ViewBuilder leading: () -> Leading = { EmptyView() }
    ) {
        self.init(
            title: Text(titleResource),
            spokenTitle: .resource(titleResource),
            actionTitle: actionTitle,
            action: action,
            leading: leading
        )
    }

    /// Creates a toast titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        actionTitle: Text? = nil,
        action: (() -> Void)? = nil,
        @ViewBuilder leading: () -> Leading = { EmptyView() }
    ) {
        self.init(
            title: Text(title),
            spokenTitle: .plain(String(title)),
            actionTitle: actionTitle,
            action: action,
            leading: leading
        )
    }

    /// Creates a toast titled by a `Text` you have formatted or styled.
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

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.toastDismissal) private var dismissal
    @EnvironmentLog private var log

    /// The toast.
    public var body: some View {
        let tokens = theme.components.toast
        let shape = theme.corners.shape(for: .floatingControl)
        let padding = TokenSafety.padding(
            (tokens.padding ?? theme.theme.sizes.controlPadding(.large)).scaled(by: theme.density.scale)
        )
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
                .viewAccessibility(ToastLook.wholeAccessibility)
            } else {
                HStack(spacing: theme.spacing.medium) {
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
        .frame(maxWidth: ToastLook.maximumWidth)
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

extension View {
    /// Shows a ``Toast`` for `item` at `edge` while `item` isn't nil, and takes it away after `duration`, or sooner when
    /// a person swipes it back towards the edge or uses its action, setting `item` to nil.
    ///
    /// ```swift
    /// List(cart.lines) { … }
    ///     .toast(item: $notice) { notice in
    ///         Toast(notice.title, actionTitle: Text("Undo")) { undo(notice) }
    ///     }
    /// ```
    ///
    /// The toast slides in from `edge` and back out in the theme's motion, or fades where motion is reduced. It stays
    /// for `duration`, twice as long while VoiceOver runs, so it can be heard and reached. A new item replaces the toast
    /// showing and starts its time again. It's drawn over this view, inset from the edge by the toast's margin, inside
    /// the safe area.
    ///
    /// It announces each toast to VoiceOver as it appears, and writes to the log under "ui.toast", as ``Toast`` says.
    ///
    /// Don't show a toast for every change people make: show one where undoing or going to the result helps.
    ///
    /// - Made of: the ``Toast`` `content` makes, over this view, with its time, its swipe and its announcement.
    /// - Used by: an app's screens that confirm what people did, or say that something arrived.
    ///
    /// - Parameters:
    ///   - item: What the toast is for; nil while none shows. The toast sets it to nil when it goes.
    ///   - edge: The edge the toast shows at: the bottom by default, or the top for something that arrived elsewhere.
    ///   - duration: How long the toast stays; four seconds by default.
    ///   - content: The toast for an item.
    public func toast<Item: Identifiable, Leading: View>(
        item: Binding<Item?>,
        edge: VerticalEdge = .bottom,
        duration: Duration = .seconds(4),
        @ViewBuilder content: @escaping (Item) -> Toast<Leading>
    ) -> some View {
        modifier(ToastPresenter(item: item, edge: edge, duration: duration, toast: content))
    }
}

/// Shows a toast over the view, times it, follows a swipe away, and writes and announces what happens to it.
private struct ToastPresenter<Item: Identifiable, Leading: View>: ViewModifier {
    let item: Binding<Item?>
    let edge: VerticalEdge
    let duration: Duration
    let toast: (Item) -> Toast<Leading>

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverRunning
    @EnvironmentLog private var log
    @State private var dragOffset: CGFloat = 0
    @State private var pendingReason: ToastDismissal.Reason?
    @AccessibilityFocusState private var isReadingToast: Bool

    func body(content: Content) -> some View {
        let tokens = theme.components.toast
        let margin = TokenSafety.spacing(tokens.margin, in: theme, standard: theme.spacing.large)
        content
            .overlay(alignment: edge == .top ? .top : .bottom) {
                if let shown = item.wrappedValue {
                    toast(shown)
                        .padding(margin)
                        .offset(y: dragOffset)
                        .gesture(swipe)
                        .accessibilityFocused($isReadingToast)
                        .environment(\.toastDismissal, ToastDismissal { reason in dismiss(reason) })
                        .motionTransition(.move(edge: edge == .top ? .top : .bottom).combined(with: .opacity))
                        .id(shown.id)
                }
            }
            .animation(theme.motion.animation(.standard), value: item.wrappedValue?.id)
            .task(id: item.wrappedValue?.id) {
                guard item.wrappedValue != nil else { return }
                let shownFor = ToastLook.duration(duration, isVoiceOverRunning: isVoiceOverRunning)
                if await ToastLook.expires(after: shownFor, stopwatch: Stopwatch(ContinuousClock())) {
                    dismiss(.timeout)
                }
            }
            .onAppear {
                if item.wrappedValue != nil {
                    showed()
                }
            }
            .onChange(of: item.wrappedValue?.id) { previous, current in
                changed(from: previous, to: current)
            }
    }

    /// Follows a swipe back towards the toast's edge, and dismisses it past the threshold or springs it back.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: ToastLook.dragStart)
            .onChanged { drag in
                dragOffset = ToastLook.offset(following: drag.translation.height, edge: edge)
            }
            .onEnded { drag in
                if ToastLook.dismisses(drag.translation.height, edge: edge) {
                    dismiss(.swipe)
                } else {
                    withAnimation(theme.motion.animation(.quick)) {
                        dragOffset = 0
                    }
                }
            }
    }

    /// Takes the toast away for `reason`, which the log writes as it goes.
    private func dismiss(_ reason: ToastDismissal.Reason) {
        guard item.wrappedValue != nil else { return }
        pendingReason = reason
        withAnimation(theme.motion.animation(.standard)) {
            item.wrappedValue = nil
        }
    }

    /// The toast's item changed from `previous` to `current`: writes the toast that went, and the one that showed.
    private func changed(from previous: Item.ID?, to current: Item.ID?) {
        if previous != nil {
            ToastEvents(log: log).dismissed(reason: pendingReason ?? (current == nil ? .app : .replaced))
        }
        pendingReason = nil
        dragOffset = 0
        if current != nil {
            showed()
        }
    }

    /// A toast showed: writes it, and announces it, by its title where the kit can read it, or else by moving
    /// VoiceOver to it.
    private func showed() {
        guard let shown = item.wrappedValue else { return }
        let events = ToastEvents(log: log)
        let made = toast(shown)
        events.shown(edge: edge, hasAction: made.hasAction)
        switch ToastLook.cue(spokenTitle: made.spokenTitle?.resolved(in: locale)) {
        case .speak(let words):
            events.announced(spoken: true)
            announcer.announce(words)
        case .moveFocus:
            events.announced(spoken: false)
            isReadingToast = true
        }
    }
}

/// What a toast's action and swipe ask of the view showing it: to take it away, and why.
struct ToastDismissal: Sendable {
    /// Why a toast went.
    enum Reason: Hashable, Sendable, CaseIterable {
        /// Its time ran out.
        case timeout
        /// A person swiped it away.
        case swipe
        /// A person used its action.
        case action
        /// A person dismissed it with its named action, through VoiceOver, Voice Control or Full Keyboard Access.
        case accessibility
        /// The app set its item to nil.
        case app
        /// The app showed another toast in its place.
        case replaced
    }

    /// Takes the toast away for a reason.
    let dismiss: @MainActor @Sendable (Reason) -> Void
}

extension EnvironmentValues {
    /// What takes away the toast a view is in; nil outside `toast(item:edge:duration:content:)`.
    @Entry var toastDismissal: ToastDismissal?
}

/// How a toast times out, follows a swipe and is announced, and what VoiceOver hears of it.
enum ToastLook {
    /// The widest a toast grows, in points, so on a wide screen it stays a note rather than a bar.
    static let maximumWidth: CGFloat = 560
    /// How far a finger moves before a toast follows it, in points.
    static let dragStart: CGFloat = 8

    /// What VoiceOver hears of a toast with a button: a group whose words and button keep their own elements.
    static let accessibility = ViewAccessibility(element: .container)

    /// What VoiceOver hears of a toast's words: one element, offering "Dismiss" among its actions.
    static let wordsAccessibility = ViewAccessibility(
        element: .combined,
        actions: [ViewAccessibility.NamedAction(.kit(dismissWords), runs: DismissAction.dismiss)]
    )

    /// What VoiceOver hears of a toast that's one button: its words, as the system reads a button.
    static let wholeAccessibility = ViewAccessibility(element: .combined)

    /// The one named action a toast's words offer.
    enum DismissAction: Hashable, Sendable {
        /// Take the toast away.
        case dismiss
    }

    /// "Dismiss": the action that takes a toast away, offered in place of the swipe.
    static var dismissWords: LocalizedStringResource {
        LocalizedStringResource(
            "Dismiss",
            bundle: #bundle,
            comment: """
                Another name Voice Control answers to for the X button that closes a banner; and the action that \
                takes a short note at the edge of the screen away, offered in place of swiping it.
                """
        )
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

    /// What the toast's action does: writes it to `events`, runs `action`, then takes the toast away through
    /// `dismissal`.
    @MainActor
    static func act(events: ToastEvents, dismissal: ToastDismissal?, action: () -> Void) {
        events.actionTapped()
        action()
        dismissal?.dismiss(.action)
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
        Toast(String("Added to cart"), actionTitle: Text(verbatim: "View")) {}
        Toast(String("Ada sent a photo"), action: {}) {
            Avatar("Ada Lovelace", size: .small)
        }
        Toast(String("Saved"))
            .frame(width: 240)
    }
}
