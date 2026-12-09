import NamusKitMessaging
import NamusKitUI

/// What the composer is writing: a new message, a reply to one, or new words for one the person sent.
///
/// A reply and an edit carry the quote the bar above the composer shows, kept current as the message they're about
/// changes.
public enum ComposerMode: Sendable, Equatable {
    /// A new message.
    case newMessage
    /// A reply to the message with this identifier, quoting it.
    case reply(Message.ID, quote: QuoteSummary)
    /// New words for the message with this identifier, which the person sent, quoting it as it is.
    case edit(Message.ID, quote: QuoteSummary)

    /// The message the composer writes about: the one replied to or edited; nil for a new message.
    public var messageID: Message.ID? {
        switch self {
        case .newMessage: nil
        case .reply(let id, _), .edit(let id, _): id
        }
    }

    /// The quote the bar above the composer shows; nil for a new message.
    public var quote: QuoteSummary? {
        switch self {
        case .newMessage: nil
        case .reply(_, let quote), .edit(_, let quote): quote
        }
    }
}
