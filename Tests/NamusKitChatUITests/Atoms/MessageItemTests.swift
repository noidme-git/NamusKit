import NamusKitChatUI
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
            status: .delivered,
            isEdited: true,
            reactions: [reaction("👍", by: asha)]
        )
        let item = MessageItem(message, run: .first, people: people)
        #expect(item.id == key("m1", from: you))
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

    @Test("A message's part comes with it for the app's view to draw, its words the fallback; none once deleted")
    func carriesPart() {
        var message = incoming("An offer of 5", id: "o")
        message.body.part = offer
        let item = MessageItem(message, people: people)
        #expect(item.part == offer)
        #expect(item.text == "An offer of 5")
        #expect(item.kind == .text)
        message.isDeleted = true
        #expect(MessageItem(message, people: people).part == nil)
        #expect(MessageItem(incoming("Words"), people: people).part == nil)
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
            status: .read,
            attachments: [MessageRecord.Attachment(reference: "p", contentType: "image/jpeg")],
            inReplyTo: id("original"),
            isEdited: true,
            reactions: [reaction("😂", by: asha)]
        )
        message.isDeleted = true
        message.body = MessageRecord.Body(text: "leftover")
        let item = MessageItem(message, quoting: incoming("Original", id: "original"), people: people)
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

    @Test("A reply carries the key of the message it replies to, and its quote")
    func reply() {
        let original = incoming("Original", id: "original")
        let item = MessageItem(outgoing("Yes", inReplyTo: id("original")), quoting: original, people: people)
        #expect(item.inReplyTo == original.key)
        #expect(item.quote == QuoteSummary(original, author: asha.author))
    }

    @Test("A reply without its original, or quoting another message, says the original isn't on this device")
    func replyWithoutItsOriginal() {
        let reply = outgoing("Yes", inReplyTo: id("original"))
        let others = [nil, incoming("Other", id: "other"), incoming("Original", id: "original", in: team.id)]
        for other in others {
            let item = MessageItem(reply, quoting: other, people: people)
            #expect(item.quote?.content == .unavailable)
            #expect(item.inReplyTo == nil)
        }
        #expect(MessageItem(outgoing("No reply"), quoting: incoming("Original", id: "original"), people: people)
            .quote == nil)
    }

    @Test("Attachments show with their descriptions from the media directory")
    func attachments() throws {
        let clip = MessageRecord.Attachment(reference: "clip", contentType: "audio/mp4")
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
        #expect(TimelineItem.message(item).id == .message(key("m1")))
        #expect(TimelineItem.day(at(0)).id == .day(at(0)))
        #expect(TimelineItem.unreadDivider(count: 3).id == TimelineItem.unreadDivider(count: 9).id)
    }

    @Test("A composer mode names the message it's about and its quote")
    func composerMode() {
        let quote = QuoteSummary(incoming("Hi"), author: asha.author)
        #expect(ComposerMode.newMessage.messageKey == nil)
        #expect(ComposerMode.newMessage.quote == nil)
        #expect(ComposerMode.reply(key("a"), quote: quote).messageKey == key("a"))
        #expect(ComposerMode.edit(key("b", from: you), quote: quote).messageKey == key("b", from: you))
        #expect(ComposerMode.edit(key("b", from: you), quote: quote).quote == quote)
    }

    @Test("Someone composing is identified as a person, and an author's colour seed is their identifier by default")
    func composingAuthor() {
        let composing = ComposingAuthor(author: asha.author, kind: .audio)
        #expect(composing.id == asha.id)
        #expect(AuthorSummary(id: asha.id, name: "X").colorSeed == asha.id.rawValue)
        #expect(AuthorSummary(id: asha.id, name: "X", colorSeed: "y").colorSeed == "y")
    }
}
