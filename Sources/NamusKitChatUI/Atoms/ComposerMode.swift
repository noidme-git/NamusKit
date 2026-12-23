import NamusKitUI

/// What the composer is writing: a new message, a reply to one, or new words for one the person sent.
///
/// A reply and an edit carry the quote the bar above the composer shows, kept current as the message they're about
/// changes.
public enum ComposerMode: Sendable, Equatable {
    /// A new message.
    case newMessage
    /// A reply to the message with this key, quoting it.
    case reply(MessageRecord.Key, quote: QuoteSummary)
    /// New words for the message with this key, which the person sent, quoting it as it is.
    case edit(MessageRecord.Key, quote: QuoteSummary)

    /// The message the composer writes about: the one replied to or edited; nil for a new message.
    public var messageKey: MessageRecord.Key? {
        switch self {
        case .newMessage: nil
        case .reply(let key, _), .edit(let key, _): key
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
