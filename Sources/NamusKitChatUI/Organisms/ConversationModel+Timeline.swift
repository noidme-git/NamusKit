import Foundation
import NamusKitCore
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
            known[message.key.id] = message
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
    func composerQuote(of message: MessageRecord) -> QuoteSummary {
        QuoteSummary(message, author: people.summary(of: message.key.author), media: media)
    }

    /// Keeps the composer's quote current with the message it's about.
    private func refreshComposerQuote(from known: [MessageRecord.ID: MessageRecord]) {
        switch composerMode {
        case .newMessage:
            return
        case .reply(let key, let quote):
            guard let message = known[key.id], message.key == key else { return }
            let current = composerQuote(of: message)
            if current != quote {
                composerMode = .reply(key, quote: current)
            }
        case .edit(let key, let quote):
            guard let message = known[key.id], message.key == key else { return }
            guard !message.isDeleted else {
                endReplyOrEdit()
                log.notice("The message being edited was deleted: the edit ends")
                return
            }
            let current = composerQuote(of: message)
            if current != quote {
                composerMode = .edit(key, quote: current)
            }
        }
    }
}
