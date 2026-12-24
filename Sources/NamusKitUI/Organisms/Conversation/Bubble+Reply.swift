import SwiftUI

/// Swipe to reply, where the app replies: what a ``Bubble`` adds round itself. The swipe offers no name of its own:
/// the bubble offers Reply by name where VoiceOver reads it, as ``BubbleLook`` says, so it's never offered twice.
struct BubbleReply: ViewModifier {
    let reply: (() -> Void)?
    let events: BubbleEvents

    func body(content: Content) -> some View {
        if let reply {
            content
                .edgeSwipeAction(edge: .leading, systemImage: BubbleLook.replySymbol) { source in
                    BubbleLook.reply(source: source, events: events, reply: reply)
                }
        } else {
            content
        }
    }
}
