import SwiftUI

/// Swipe to reply and its named action, where the app replies: what a ``Bubble`` adds round itself.
struct BubbleReply: ViewModifier {
    let reply: (() -> Void)?
    let events: BubbleEvents

    func body(content: Content) -> some View {
        if let reply {
            content
                .edgeSwipeAction(
                    edge: .leading,
                    systemImage: BubbleLook.replySymbol,
                    label: Text(BubbleLook.replyWords)
                ) { source in
                    BubbleLook.reply(source: source, events: events, reply: reply)
                }
        } else {
            content
        }
    }
}
