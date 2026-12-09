import Foundation
import NamusKitMessaging
import NamusKitUI

/// A message as a conversation's timeline shows it: everything its bubble draws, worked out from a NamusKitMessaging
/// `Message` and what the app knows of its people and media.
///
/// A ``ConversationModel`` makes one for each message it shows, joined to its neighbours by its ``run``. Make one
/// yourself for a preview, or for a screen of your own.
///
/// ```swift
/// let item = MessageItem(message, run: .first, showsAuthor: true, people: people)
/// ```
public struct MessageItem: Sendable, Equatable, Identifiable {
    /// The message's identifier: what the model's actions take.
    public var id: Message.ID
    /// Whether the person viewing sent it, or someone else did.
    public var direction: Message.Direction
    /// Where it sits in its run of messages from one author, so its bubble joins the ones beside it.
    public var run: RunPosition
    /// Who wrote it, where its bubble names them: a message from someone else in a group, first in its run. Nil
    /// elsewhere.
    public var author: AuthorSummary?
    /// Its words as they are, for the app to show with `Text(verbatim:)`; empty for files alone and once deleted.
    public var text: String
    /// The files it carries, as its bubble shows them; none once deleted.
    public var attachments: [AttachmentItem]
    /// The message it replies to, to jump to; nil for none.
    public var inReplyTo: Message.ID?
    /// The quote of the message it replies to: ``NamusKitUI/QuoteSummary/Content/unavailable`` when that message
    /// isn't on this device, and nil while there's no reply or the original is still being looked up.
    public var quote: QuoteSummary?
    /// When it was sent.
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
    /// - Parameters:
    ///   - message: The message.
    ///   - run: Where it sits in its run of messages from one author; alone by default.
    ///   - showsAuthor: Whether its bubble names its author; false by default.
    ///   - quote: The quote of the message it replies to, or nil.
    ///   - people: How the app shows the people in the conversation.
    ///   - media: Where the app keeps the descriptions of attachments' media, or nil.
    public init(
        _ message: Message,
        run: RunPosition = .alone,
        showsAuthor: Bool = false,
        quote: QuoteSummary? = nil,
        people: some PeopleDirectory,
        media: (any MediaDirectory)? = nil
    ) {
        id = message.id
        direction = message.direction
        self.run = run
        author = showsAuthor ? people.author(of: message) : nil
        text = message.isDeleted ? "" : message.body.text
        attachments = message.isDeleted
            ? []
            : message.body.attachments.map { AttachmentItem($0, descriptor: media?.descriptor(for: $0)) }
        inReplyTo = message.isDeleted ? nil : message.inReplyTo
        self.quote = message.isDeleted ? nil : quote
        date = message.sentDate
        status = message.isDeleted ? nil : DeliveryStatus(message)
        isEdited = message.isEdited && !message.isDeleted
        isDeleted = message.isDeleted
        reactions = message.isDeleted ? [] : ReactionSummary.summaries(of: message.reactions, isYours: people.isYours)
        kind = ContentKind(message, media: media)
    }
}
