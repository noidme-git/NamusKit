import NamusKitCore
import SwiftUI

extension View {
    /// Shows this view's menu while `isPresented`, as a long press on an item opens it: the screen dims, the view lifts
    /// where it was, and the actions show under it.
    ///
    /// ```swift
    /// @State private var isHeld = false
    ///
    /// NoteCard(note)
    ///     .onLongPressGesture { isHeld = true }
    ///     .previewMenu(isPresented: $isHeld, actions: [
    ///         MenuAction(id: "copy", "Copy", systemImage: "doc.on.doc") { copy(note) },
    ///         MenuAction(id: "delete", "Delete", systemImage: "trash", role: .destructive) { delete(note) }
    ///     ])
    /// ```
    ///
    /// The screen dims behind the view by the theme's ``Theme/Opacities/backdropDimming``; the view, drawn again over
    /// it, stays where it was, or moves just enough for the menu to fit, and shrinks where it's taller than the room
    /// left. It lifts with the theme's spring, growing a little with a floating control's shadow, then the actions fade
    /// in under it as a menu draws its items, on the theme's menu surface, lined up with the view's nearer edge; under
    /// Reduce Motion nothing lifts, and the menu fades in at once, as it does while VoiceOver or Switch Control runs.
    /// Choosing an action closes the menu, then runs it, so an action that presents something, such as a sheet to
    /// forward to, presents it once the menu has gone. A tap on the dimmed screen, Escape, or VoiceOver's escape closes
    /// it, and it goes at once.
    ///
    /// - States: shown, the view lifted and the menu under it; with its view moved or shrunk to fit.
    /// - Interactions: choose an action; tap outside; Escape.
    ///
    /// It's modal: VoiceOver reads only the menu, a group with its actions as buttons, then "Close" for the dimmed
    /// screen, and its escape closes it. Give the view the same actions as VoiceOver's own, such as a message's Reply
    /// and Delete, so no one needs the long press. It writes to the log under "ui.preview-menu": at notice as it shows
    /// and how it closed, outside, by an action, by a reaction or by Escape; at info each action chosen, by its place.
    /// Never the view, an action's words or its identifier.
    ///
    /// Don't use it for a menu that needs no preview: that's the system's `contextMenu`.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the menu shows: the app sets it, as a long press does, and the menu sets it to false
    ///     as it closes.
    ///   - actions: The actions, in the order they're shown, each run once the menu has gone.
    ///
    /// - Made of: the screen dimmed in black, this view drawn again, lifted with the theme's motion and an elevation
    ///   shadow, and the actions as menu items with ``Separator``s between, on the theme's menu surface, over the
    ///   screen as the kit lays its own things there.
    /// - Used by: an app's items that a long press opens a menu on, such as a conversation's messages.
    public func previewMenu(isPresented: Binding<Bool>, actions: [MenuAction]) -> some View {
        modifier(PreviewMenuPresenter(isPresented: isPresented, actions: actions, reactions: nil))
    }

    /// Shows this view's menu while `isPresented`, with a row of quick reactions over the view, as a long press on a
    /// message opens it: the screen dims, the view lifts where it was, the reactions show over it and the actions
    /// under it.
    ///
    /// ```swift
    /// @State private var isHeld = false
    /// @State private var mine: ReactionSummary.Content?
    ///
    /// Bubble(direction: .incoming, date: message.date) { Text(message.text) }
    ///     .onLongPressGesture { isHeld = true }
    ///     .previewMenu(
    ///         isPresented: $isHeld,
    ///         actions: [
    ///             MenuAction(id: "reply", "Reply", systemImage: "arrowshape.turn.up.backward") { reply(message) }
    ///         ],
    ///         reactions: [.emoji("👍"), .emoji("❤️"), .emoji("😂"), .emoji("😮"), .emoji("😢"), .emoji("🙏")],
    ///         reaction: $mine
    ///     ) {
    ///         showEmojiKeyboard()
    ///     }
    /// ```
    ///
    /// The reactions are a ``ReactionPicker`` over the view, lined up with the same edge as the actions under it: a
    /// reaction chosen sets `reaction` and closes the menu, and "+" closes it, then calls `onMoreReactions`. The rest
    /// is as without reactions: the screen dims by the theme's ``Theme/Opacities/backdropDimming``, the view lifts with
    /// the theme's spring, moved just enough or shrunk to fit, then the reactions and the actions fade in; under
    /// Reduce Motion nothing lifts, and they show at once, as they do while VoiceOver or Switch Control runs. A tap on
    /// the dimmed screen, Escape, or VoiceOver's escape closes it.
    ///
    /// - States: shown, the view lifted with the reactions over it and the menu under it; one reaction chosen or none.
    /// - Interactions: choose a reaction, "+", or an action; tap outside; Escape.
    ///
    /// It's modal: VoiceOver reads only the reactions, then the actions, then "Close" for the dimmed screen, and its
    /// escape closes it. It writes to the log under "ui.preview-menu" as without reactions, a reaction or "+" closing
    /// it as `reaction`; the picker writes its own choices.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the menu shows: the app sets it, as a long press does, and the menu sets it to false
    ///     as it closes.
    ///   - actions: The actions, in the order they're shown, each run once the menu has gone.
    ///   - reactions: The quick reactions offered, six or so.
    ///   - reaction: The person's own reaction to the view, which choosing one sets, or clears where it's the one
    ///     already chosen.
    ///   - onMoreReactions: What "+" does once the menu has gone, such as showing every emoji.
    ///
    /// - Made of: the screen dimmed in black, this view drawn again, lifted with the theme's motion and an elevation
    ///   shadow, a ``ReactionPicker`` over it, and the actions as menu items with ``Separator``s between, on the
    ///   theme's menu surface under it, over the screen as the kit lays its own things there.
    /// - Used by: an app's items that take reactions, such as a conversation's messages.
    public func previewMenu(
        isPresented: Binding<Bool>,
        actions: [MenuAction],
        reactions: [ReactionSummary.Content],
        reaction: Binding<ReactionSummary.Content?>,
        onMoreReactions: @escaping @MainActor () -> Void
    ) -> some View {
        modifier(
            PreviewMenuPresenter(
                isPresented: isPresented,
                actions: actions,
                reactions: PreviewMenuReactions(choices: reactions, selection: reaction, onMore: onMoreReactions)
            )
        )
    }
}

/// The quick reactions a preview menu offers over its view, as a ``ReactionPicker`` takes them.
struct PreviewMenuReactions {
    /// The reactions offered.
    let choices: [ReactionSummary.Content]
    /// The person's own reaction.
    let selection: Binding<ReactionSummary.Content?>
    /// What "+" does, once the menu has gone.
    let onMore: @MainActor () -> Void
}

/// Keeps where the view is on the screen, lays the menu over the screen while `isPresented`, and runs what the person
/// chose once the menu has gone.
private struct PreviewMenuPresenter: ViewModifier {
    let isPresented: Binding<Bool>
    let actions: [MenuAction]
    let reactions: PreviewMenuReactions?

    /// Where the view is on the screen, as it was last laid out.
    @State private var frame = CGRect.zero
    /// What runs once the menu has gone: the action chosen, or "+"'s.
    @State private var afterwards = PreviewMenuAfterwards()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                self.frame = frame
            }
            .presentsOverScreen(isPresented: isPresented) {
                afterwards.run()
            } content: {
                PreviewMenuLayer(
                    item: frame,
                    placesOverItem: PreviewMenuLook.placesOverItem,
                    actions: actions,
                    reactions: reactions
                ) { next in
                    afterwards.next = next
                    isPresented.wrappedValue = false
                } preview: {
                    content
                }
            }
    }
}

/// What a preview menu runs once it has gone, set as the person chooses: the action, or "+"'s.
@MainActor
final class PreviewMenuAfterwards {
    /// What runs next; nil for nothing.
    var next: (@MainActor () -> Void)?

    /// Runs what's next, once.
    func run() {
        let next = next
        self.next = nil
        next?()
    }
}
