import NamusKitCore
import SwiftUI

extension View {
    /// Shows a ``Toast`` for `item` at `edge` while `item` isn't nil, and takes it away after `duration`, or sooner
    /// when a person swipes it back towards the edge or uses its action, setting `item` to nil.
    ///
    /// ```swift
    /// List(cart.lines) { … }
    ///     .toast(item: $notice) { notice in
    ///         Toast(notice.title, actionTitle: "Undo") { undo(notice) }
    ///     }
    /// ```
    ///
    /// The toast slides in from `edge` and back out in the theme's motion, or fades where motion is reduced. It stays
    /// for `duration`, twice as long while VoiceOver or Switch Control runs, so it can be heard and reached, and never
    /// goes while a person reads it with either or swipes it: once they let go, it has its whole time again. A new
    /// item replaces the toast showing and starts its time again. It's drawn over this view, inset from the edge by
    /// the toast's margin, inside the safe area.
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

/// Shows a toast over the view, times it, holding it while it's read or swiped, follows a swipe away, and writes and
/// announces what happens to it.
private struct ToastPresenter<Item: Identifiable, Leading: View>: ViewModifier {
    let item: Binding<Item?>
    let edge: VerticalEdge
    let duration: Duration
    let toast: (Item) -> Toast<Leading>

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @Environment(\.viewClock) private var clock
    @EnvironmentLog private var log
    @AssistiveTechnologyRunning private var isAssistiveTechnologyRunning
    @State private var dragOffset: CGFloat = 0
    @State private var pendingReason: ToastDismissal.Reason?
    /// Whether a finger is on the toast, swiping it: it turns false whenever the swipe ends, also where the system
    /// cancelled it.
    @GestureState private var isSwiping = false
    @AccessibilityFocusState private var isReadingToast: Bool

    func body(content: Content) -> some View {
        let tokens = theme.components.toast
        let margin = TokenSafety.spacing(tokens.margin, in: theme, standard: theme.spacing.large)
        let wait = ToastWait(
            shown: item.wrappedValue?.id,
            isRead: isReadingToast,
            isSwiped: isSwiping,
            isAssistiveTechnologyRunning: isAssistiveTechnologyRunning
        )
        content
            .overlay(alignment: edge == .top ? .top : .bottom) {
                if let shown = item.wrappedValue {
                    toast(shown)
                        .dismissing(through: dismissal)
                        .padding(margin)
                        .offset(y: dragOffset)
                        .gesture(swipe)
                        .accessibilityFocused($isReadingToast)
                        .motionTransition(.move(edge: edge == .top ? .top : .bottom).combined(with: .opacity))
                        .id(shown.id)
                }
            }
            .animation(theme.motion.animation(.standard), value: item.wrappedValue?.id)
            .task(id: wait) {
                guard let time = wait.time(for: duration) else { return }
                await ToastLook.timeOut(after: time, stopwatch: clock.stopwatch(), dismissal: dismissal)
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
        DragGesture(minimumDistance: HitArea.dragDistance)
            .updating($isSwiping) { _, isSwiping, _ in isSwiping = true }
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

    /// What takes the toast away: its time, its action and its named "Dismiss".
    private var dismissal: ToastDismissal {
        ToastDismissal { reason in dismiss(reason) }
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

/// What a toast's time, its action, its named "Dismiss" and its swipe ask of the view showing it: to take it away,
/// and why. The view hands it to the toast through `dismissing(through:)`.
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

/// What a shown toast's time hangs on: the toast showing, whether VoiceOver or Switch Control is on it or a finger
/// swipes it, and whether either runs. A change to any of it starts the toast's time again, whole.
struct ToastWait<ID: Hashable>: Hashable {
    /// The toast showing; nil while none does.
    let shown: ID?
    /// Whether VoiceOver or Switch Control is on the toast, reading it.
    let isRead: Bool
    /// Whether a finger is on the toast, swiping it.
    let isSwiped: Bool
    /// Whether VoiceOver or Switch Control runs.
    let isAssistiveTechnologyRunning: Bool

    /// How long the toast waits before it goes by itself: `duration`, twice as long while VoiceOver or Switch Control
    /// runs, so it can be heard and reached, never below zero. Nil, no wait at all, while none shows or while a person
    /// holds it, reading it with VoiceOver or Switch Control or swiping it, so it never goes from under them; focus on
    /// it while neither runs holds nothing, as no one reads it there.
    func time(for duration: Duration) -> Duration? {
        guard shown != nil, !isSwiped, !(isRead && isAssistiveTechnologyRunning) else { return nil }
        let time = max(duration, .zero)
        return isAssistiveTechnologyRunning ? time * 2 : time
    }
}
