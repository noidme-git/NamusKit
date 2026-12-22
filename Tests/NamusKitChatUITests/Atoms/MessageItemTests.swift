import NamusKitChatUI
import NamusKitMessaging
import NamusKitUI
import SwiftUI
import Testing

/// A message becomes what its bubble draws, and a deleted one shows nothing of what it held.
struct MessageItemTests {
    let people = TestPeople()

    @Test("A sent message shows its words, marks, reactions and edit")
    func outgoingMessage() {
        let message = outgoing(
            "On my way",
            id: "m1",
            at: 60,
            state: .delivered,
            editedAt: 90,
            reactions: [reaction("👍", by: asha)]
        )
        let item = MessageItem(message, run: .first, people: people)
        #expect(item.id == id("m1"))
        #expect(item.direction == .outgoing)
        #expect(item.run == .first)
        #expect(item.text == "On my way")
        #expect(item.date == at(60))
        #expect(item.status == .delivered)
        #expect(item.isEdited)
        #expect(!item.isDeleted)
        #expect(item.reactions == [ReactionSummary(.emoji("👍"), count: 1)])
        #expect(item.kind == .text)
        #expect(item.author == nil)
    }

    @Test("The author shows only where the bubble names them")
    func author() {
        let message = incoming("Hi", from: ravi, in: team.id)
        #expect(MessageItem(message, showsAuthor: true, people: people).author == ravi.author)
        #expect(MessageItem(message, showsAuthor: false, people: people).author == nil)
    }

    @Test("A message from someone else shows no marks")
    func incomingHasNoMarks() {
        #expect(MessageItem(incoming("Hi"), people: people).status == nil)
    }

    @Test("A deleted message shows nothing it held: no words, files, quote, marks, reactions or edit")
    func deletedShowsNothing() {
        var message = outgoing(
            "",
            state: .read,
            attachments: [Message.Attachment(reference: "p", contentType: "image/jpeg")],
            inReplyTo: id("original"),
            editedAt: 5,
            reactions: [reaction("😂", by: asha)]
        )
        message.isDeleted = true
        message.body = Message.Body(text: "leftover")
        let quote = QuoteSummary(incoming("Original"), author: asha.author)
        let item = MessageItem(message, quote: quote, people: people)
        #expect(item.isDeleted)
        #expect(item.text.isEmpty)
        #expect(item.attachments.isEmpty)
        #expect(item.inReplyTo == nil)
        #expect(item.quote == nil)
        #expect(item.status == nil)
        #expect(item.reactions.isEmpty)
        #expect(!item.isEdited)
        #expect(item.kind == .deleted)
    }

    @Test("A reply carries the message it replies to and its quote")
    func reply() {
        let quote = QuoteSummary(incoming("Original"), author: asha.author)
        let item = MessageItem(outgoing("Yes", inReplyTo: id("original")), quote: quote, people: people)
        #expect(item.inReplyTo == id("original"))
        #expect(item.quote == quote)
    }

    @Test("Attachments show with their descriptions from the media directory")
    func attachments() throws {
        let clip = Message.Attachment(reference: "clip", contentType: "audio/mp4")
        let media = TestMedia(descriptors: ["clip": try descriptor(.voiceNote, duration: .seconds(4))])
        let item = MessageItem(incoming("", attachments: [clip]), people: people, media: media)
        #expect(item.attachments.map(\.kind) == [.voice(.seconds(4))])
        #expect(item.kind == .voice(.seconds(4)))
    }
}

/// The small values a timeline and a composer are made of.
struct TimelineValueTests {
    @Test("Timeline items are identified by message, by day and as the one unread line")
    func identifiers() {
        let item = MessageItem(incoming("Hi", id: "m1"), people: TestPeople())
        #expect(TimelineItem.message(item).id == .message(id("m1")))
        #expect(TimelineItem.day(at(0)).id == .day(at(0)))
        #expect(TimelineItem.unreadDivider(count: 3).id == TimelineItem.unreadDivider(count: 9).id)
    }

    @Test("A composer mode names the message it's about and its quote")
    func composerMode() {
        let quote = QuoteSummary(incoming("Hi"), author: asha.author)
        #expect(ComposerMode.newMessage.messageID == nil)
        #expect(ComposerMode.newMessage.quote == nil)
        #expect(ComposerMode.reply(id("a"), quote: quote).messageID == id("a"))
        #expect(ComposerMode.edit(id("b"), quote: quote).messageID == id("b"))
        #expect(ComposerMode.edit(id("b"), quote: quote).quote == quote)
    }

    @Test("Someone composing is identified by their fingerprint, and an author's colour seed is it by default")
    func composingAuthor() {
        let composing = ComposingAuthor(author: asha.author, kind: .audio)
        #expect(composing.id == asha.fingerprint)
        #expect(AuthorSummary(id: asha.fingerprint, name: "X").colorSeed == asha.fingerprint.hexEncodedString())
        #expect(AuthorSummary(id: asha.fingerprint, name: "X", colorSeed: "y").colorSeed == "y")
    }
}
