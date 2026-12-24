import Foundation
import NamusKitCore
import NamusKitUI

extension ConversationModel {
    // MARK: The timeline

    /// Lays the timeline out again from the messages shown, with where their offers stand now, and the composer's quote
    /// with it.
    func rebuildTimeline() {
        releaseShownOfferAnswers()
        let offers = OfferProgress(messages, at: now())
        let layout = TimelineLayout(
            runPolicy: runPolicy,
            calendar: calendar,
            isGroup: conversation?.kind == .group,
            people: people,
            media: media,
            offers: offers,
            offerPolicy: offerAnswers
        )
        // A reply quotes the first in history of the messages with the identifier it names, shown or looked up.
        var known = quotedMessages
        for message in messages {
            if let other = known[message.key.id], other.key != message.key, other.comesBefore(message) { continue }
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
        refreshComposerQuote()
        takeOfferProgress(offers)
    }

    /// The quote of `message` above the composer.
    func composerQuote(of message: MessageRecord) -> QuoteSummary {
        QuoteSummary(message, author: people.summary(of: message.key.author), media: media)
    }

    /// Keeps the composer's quote current with the message it's about, found by its key among those shown or quoted.
    private func refreshComposerQuote() {
        switch composerMode {
        case .newMessage:
            return
        case .reply(let key, let quote):
            guard let message = knownMessage(key) else { return }
            let current = composerQuote(of: message)
            if current != quote {
                composerMode = .reply(key, quote: current)
            }
        case .edit(let key, let quote):
            guard let message = knownMessage(key) else { return }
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

    /// The message with `key`, shown or looked up for a quote, or nil.
    private func knownMessage(_ key: MessageRecord.Key) -> MessageRecord? {
        message(key) ?? quotedMessages[key.id].flatMap { $0.key == key ? $0 : nil }
    }
}
