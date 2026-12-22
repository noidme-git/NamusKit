import Foundation
import NamusKitIdentity
import Testing
@testable import NamusKitMessaging

struct ConversationTests {
    @Test func aConversationWithAPersonIsKeyedByTheirFingerprint() {
        let person = Identity().publicIdentity
        let conversation = Conversation(with: person)

        #expect(conversation.id == .direct(person.fingerprint))
        #expect(conversation.kind == .direct)
        #expect(conversation.participants == [person])
        #expect(conversation.isValid)
    }

    @Test func twoConversationsWithOnePersonHaveOneID() {
        let person = Identity().publicIdentity

        #expect(Conversation(with: person, title: "Ana").id == Conversation(with: person, isMuted: true).id)
    }

    @Test(arguments: [
        Conversation.ID.direct(Identity().fingerprint),
        .group("team"),
        .group("with:colons/and spaces")
    ])
    func anIDReadsBackFromItsDescription(id: Conversation.ID) {
        #expect(Conversation.ID(id.description) == id)
    }

    @Test(arguments: ["", "direct:", "direct:abc", "group:", "chat:1", "group:" + String(repeating: "x", count: 129)])
    func textThatIsNotAnIDReadsAsNil(text: String) {
        #expect(Conversation.ID(text) == nil)
    }

    @Test func aConversationWithAPersonHoldsExactlyThatPerson() {
        var conversation = Conversation(with: Identity().publicIdentity)
        conversation.participants = [Identity().publicIdentity]
        #expect(!conversation.isValid)

        conversation.participants = []
        #expect(!conversation.isValid)
    }

    @Test func aGroupHasNoParticipantTwice() {
        let member = Identity().publicIdentity
        #expect(!Conversation(group: "g", participants: [member, member]).isValid)
        #expect(Conversation(group: "g", participants: [member]).isValid)
        #expect(Conversation(group: "g", participants: []).isValid)
        #expect(!Conversation(group: "", participants: [member]).isValid)
    }

    @Test func aParticipantIsFoundByFingerprint() {
        let ana = Identity().publicIdentity
        let ben = Identity().publicIdentity
        let group = Conversation(group: "g", participants: [ana, ben])

        #expect(group.participant(ben.fingerprint) == ben)
        #expect(group.participant(Identity().fingerprint) == nil)
    }
}

struct MessageTests {
    private let author = Identity().fingerprint
    private let conversationID = Conversation.ID.group("g")

    @Test func anOutgoingMessageIsReadAndAnIncomingOneIsNotByDefault() {
        let outgoing = storedMessage("a", in: conversationID, author: author, direction: .outgoing)
        let incoming = storedMessage("a", in: conversationID, author: author, direction: .incoming)

        #expect(outgoing.isRead)
        #expect(!incoming.isRead)
    }

    @Test func aBodyOfWhiteSpaceIsEmptyAndOneWithAnAttachmentIsNot() {
        #expect(Message.Body(text: " \n\t").isEmpty)
        let photo = Message.Attachment(reference: "r", contentType: "image/jpeg")
        #expect(!Message.Body(text: "", attachments: [photo]).isEmpty)
        #expect(!Message.Body(text: "hi").isEmpty)
    }

    @Test func anIncomingMessageHasNoDeliveryState() {
        let message = Message(
            conversationID: conversationID,
            author: author,
            direction: .incoming,
            sentDate: startDate,
            body: .init(text: "a"),
            deliveryStates: [Identity().fingerprint: .delivered]
        )
        #expect(message.deliveryState == nil)
    }

    @Test func aGroupMessageShowsItsLeastAdvancedState() {
        let ana = Identity().fingerprint
        let ben = Identity().fingerprint
        var message = Message(
            conversationID: conversationID,
            author: author,
            direction: .outgoing,
            sentDate: startDate,
            body: .init(text: "a"),
            deliveryStates: [ana: .read, ben: .delivered]
        )
        #expect(message.deliveryState == .delivered)

        message.deliveryStates[ben] = .read
        #expect(message.deliveryState == .read)

        message.deliveryStates[ben] = .failed(.expired)
        #expect(message.deliveryState == .failed(.expired))
    }

    @Test func messageIDsAreUniqueAndKeepTheirText() {
        #expect(Message.ID() != Message.ID())
        #expect(Message.ID(rawValue: "abc")?.rawValue == "abc")
        #expect(Message.ID(rawValue: "") == nil)
        #expect(Message.ID(rawValue: String(repeating: "x", count: 129)) == nil)
        #expect(Message.ID(rawValue: String(repeating: "x", count: 128)) != nil)
    }
}
