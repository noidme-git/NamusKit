import Foundation
import NamusKitCore
import NamusKitMessaging
import NamusKitUI

extension ConversationModel {
    // MARK: The timeline

    /// Lays the timeline out again from the messages shown, and the composer's quote with it.
    func rebuildTimeline() {
        let layout = TimelineLayout(
            runPolicy: runPolicy,
            calendar: calendar,
            isGroup: conversation?.kind == .group,
            people: people,
            media: media
        )
        var known = quotedMessages
        for message in messages {
            known[message.id] = message
        }
        let items = layout.items(
            for: messages,
            unreadDivider: unreadDivider,
            quoted: known,
            pendingQuotes: pendingQuotes
        )
        if items != timeline {
            timeline = items
        }
        refreshComposerQuote(from: known)
    }

    /// The quote of `message` above the composer.
    func composerQuote(of message: Message) -> QuoteSummary {
        QuoteSummary(message, author: people.summary(of: message.author), media: media)
    }

    /// Keeps the composer's quote current with the message it's about.
    private func refreshComposerQuote(from known: [Message.ID: Message]) {
        switch composerMode {
        case .newMessage:
            return
        case .reply(let id, let quote):
            guard let message = known[id] else { return }
            let current = composerQuote(of: message)
            if current != quote {
                composerMode = .reply(id, quote: current)
            }
        case .edit(let id, let quote):
            guard let message = known[id] else { return }
            guard !message.isDeleted else {
                endReplyOrEdit()
                log.notice("The message being edited was deleted: the edit ends")
                return
            }
            let current = composerQuote(of: message)
            if current != quote {
                composerMode = .edit(id, quote: current)
            }
        }
    }
}
