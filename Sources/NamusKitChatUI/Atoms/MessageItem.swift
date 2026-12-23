import Foundation
import NamusKitUI

/// A message as a conversation's timeline shows it: everything its bubble draws, worked out from a ``MessageRecord``
/// and what the app knows of its people and media.
///
/// A ``ConversationModel`` makes one for each message it shows, joined to its neighbours by its ``run``. Make one
/// yourself for a preview, or for a screen of your own.
///
/// ```swift
/// let item = MessageItem(reply, run: .first, showsAuthor: true, quoting: original, people: people)
/// ```
public struct MessageItem: Sendable, Equatable, Identifiable {
    /// The message's key: what the model's actions take.
    public var id: MessageRecord.Key
    /// Whether the person viewing sent it, or someone else did.
    public var direction: MessageRecord.Direction
    /// Where it sits in its run of messages from one author, so its bubble joins the ones beside it.
    public var run: RunPosition
    /// Who wrote it, where its bubble names them: a message from someone else in a group, first in its run. Nil
    /// elsewhere.
    public var author: AuthorSummary?
    /// Its words as they are, for the app to show with `Text(verbatim:)`; empty for files alone and once deleted.
    public var text: String
    /// The files it carries, as its bubble shows them; none once deleted.
    public var attachments: [AttachmentItem]
    /// The part the app defines that it carries, such as a shared item, for the app's view to draw when it knows the
    /// part's kind and version; ``text`` is its fallback, shown otherwise. Nil for none, and once deleted.
    public var part: MessageRecord.Part?
    /// The card of the offer step it carries, a make or a counter, for NamusKitUI's `OfferCard`: where the offer
    /// stands, whether the person took the step, and the answers they may give now. Nil for an answer, which shows as
    /// its words, for a message with no offer, and once deleted.
    public var offer: OfferSummary?
    /// The message it replies to, to jump to with ``ConversationModel/loadOlderMessages(through:)`` and find in the
    /// timeline: nil for no reply, and while the message it replies to isn't known, as when it's still being looked up
    /// or isn't on this device.
    public var inReplyTo: MessageRecord.Key?
    /// The quote of the message it replies to: ``NamusKitUI/QuoteSummary/Content/unavailable`` when that message
    /// isn't on this device, and nil while there's no reply or the original is still being looked up.
    public var quote: QuoteSummary?
    /// When its author sent it, by their clock.
    public var date: Date
    /// For a message the person sent, the marks it shows; nil for anyone else's, and once deleted.
    public var status: DeliveryStatus?
    /// Whether its author edited it.
    public var isEdited: Bool
    /// Whether its author deleted it for everyone: its bubble says so, and shows nothing of it.
    public var isDeleted: Bool
    /// Its reactions, most given first; none once deleted.
    public var reactions: [ReactionSummary]
    /// What kind of message it is, for its accessibility label: its first file's kind, words, or deleted.
    public var kind: ContentKind

    /// A message as its bubble shows it.
    ///
    /// A reply quotes `original` when it's the message the reply names, in the same conversation: the quote shows it,
    /// and ``inReplyTo`` names it. Without it, the quote says the message isn't on this device.
    ///
    /// - Parameters:
    ///   - message: The message.
    ///   - run: Where it sits in its run of messages from one author; alone by default.
    ///   - showsAuthor: Whether its bubble names its author; false by default.
    ///   - original: The message it replies to, when the app has it; none by default.
    ///   - offer: The card of the offer step it carries, from ``OfferProgress/summary(of:for:policy:)`` over the
    ///     conversation's messages; none by default. It's dropped for a message with no offer, and once deleted.
    ///   - people: How the app shows the people in the conversation.
    ///   - media: Where the app keeps the descriptions of attachments' media, or nil.
    public init(
        _ message: MessageRecord,
        run: RunPosition = .alone,
        showsAuthor: Bool = false,
        quoting original: MessageRecord? = nil,
        offer: OfferSummary? = nil,
        people: some PeopleDirectory,
        media: (any MediaDirectory)? = nil
    ) {
        id = message.key
        direction = message.direction
        self.run = run
        author = showsAuthor ? people.summary(of: message.key.author) : nil
        text = message.isDeleted ? "" : message.body.text
        attachments = message.isDeleted
            ? []
            : message.body.attachments.map { AttachmentItem($0, descriptor: media?.descriptor(for: $0)) }
        part = message.isDeleted ? nil : message.body.part
        self.offer = message.isDeleted || message.body.offer == nil ? nil : offer
        let original = original.flatMap { Self.repliesTo($0, message) ? $0 : nil }
        inReplyTo = original?.key
        if message.isDeleted || message.inReplyTo == nil {
            quote = nil
        } else {
            quote = original.map { QuoteSummary($0, author: people.summary(of: $0.key.author), media: media) }
                ?? .unavailable
        }
        date = message.sentDate
        status = message.direction == .outgoing && !message.isDeleted ? message.status : nil
        isEdited = message.isEdited && !message.isDeleted
        isDeleted = message.isDeleted
        reactions = message.isDeleted ? [] : ReactionSummary.summaries(of: message.reactions, you: people.you)
        kind = ContentKind(message, media: media)
    }

    /// Whether `message`, not deleted, replies to `original`: the message of its conversation with the identifier it
    /// names.
    static func repliesTo(_ original: MessageRecord, _ message: MessageRecord) -> Bool {
        !message.isDeleted
            && message.inReplyTo == original.key.id
            && message.key.conversationID == original.key.conversationID
    }
}
