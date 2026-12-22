import Foundation
import NamusKitChatUI
import NamusKitIdentity
import NamusKitMessaging
import NamusKitSync
import NamusKitTesting
import NamusKitUI
import Testing

/// A message's delivery state, as NamusKitMessaging keeps it, maps to the marks NamusKitUI draws.
struct DeliveryStatusTests {
    @Test(
        "Each delivery state shows its marks",
        arguments: [
            (DeliveryState.queued, DeliveryStatus.pending),
            (.sending, .pending),
            (.accepted, .sent),
            (.delivered, .delivered),
            (.read, .read),
            (.failed(.expired), .failed),
            (.failed(.refused), .failed),
            (.failed(.evicted), .failed)
        ]
    )
    func mapsEachState(state: DeliveryState, status: DeliveryStatus) {
        #expect(DeliveryStatus(MessagingFixtures.outgoing(state: state)) == status)
    }

    @Test("A message from someone else shows no marks")
    func incomingHasNone() {
        #expect(DeliveryStatus(MessagingFixtures.incoming()) == nil)
    }

    @Test("A message deleted for everyone shows no marks, whatever it reached", arguments: [
        DeliveryState.queued, .accepted, .delivered, .read, .failed(.refused)
    ])
    func deletedHasNone(state: DeliveryState) {
        #expect(DeliveryStatus(MessagingFixtures.outgoing(state: state, isDeleted: true)) == nil)
    }

    @Test("A message sent to no participant shows no marks")
    func noParticipantHasNone() {
        let alone = Conversation(group: "alone", participants: [])
        #expect(DeliveryStatus(MessagingFixtures.outgoing(in: alone)) == nil)
    }

    @Test("A group message shows its least advanced member's state")
    func groupShowsTheLeastAdvanced() {
        var message = MessagingFixtures.outgoing(in: MessagingFixtures.team, state: .read)
        message.deliveryStates[MessagingFixtures.ravi.fingerprint] = .delivered
        #expect(DeliveryStatus(message) == .delivered)
        message.deliveryStates[MessagingFixtures.ravi.fingerprint] = .sending
        #expect(DeliveryStatus(message) == .pending)
    }

    @Test("A group message that failed for one member shows failed, whatever the others reached")
    func groupFailureWins() {
        var message = MessagingFixtures.outgoing(in: MessagingFixtures.team, state: .read)
        message.deliveryStates[MessagingFixtures.ravi.fingerprint] = .failed(.refused)
        #expect(DeliveryStatus(message) == .failed)
    }
}

/// A NamusKitMessaging message's kind is its first attachment's, as a record's is.
struct ContentKindMessagingTests {
    @Test("A message's kind is its first attachment's, words alone are text, and a deleted one is deleted")
    func messageKind() throws {
        let photo = Message.Attachment(reference: "photo", contentType: "image/jpeg")
        let voice = Message.Attachment(reference: "voice", contentType: "audio/mp4", byteCount: 9, name: nil)
        #expect(ContentKind(MessagingFixtures.incoming()) == .text)
        #expect(ContentKind(MessagingFixtures.incoming(attachments: [photo, voice])) == .photo)
        let media = TestMedia(descriptors: ["voice": try descriptor(.voiceNote, duration: .seconds(3))])
        #expect(ContentKind(MessagingFixtures.incoming(attachments: [voice]), media: media) == .voice(.seconds(3)))
        #expect(ContentKind(MessagingFixtures.incoming(attachments: [photo], isDeleted: true)) == .deleted)
    }
}

/// NamusKitMessaging's messages, for the adapters that read them: people with keys worked out from their names.
enum MessagingFixtures {
    static let you = Identity(testSeed: "you")
    static let asha = Identity(testSeed: "asha")
    static let ravi = Identity(testSeed: "ravi")

    /// The conversation with Asha.
    static let chat = Conversation(with: asha.publicIdentity)
    /// A group with Asha and Ravi.
    static let team = Conversation(group: "team", participants: [asha.publicIdentity, ravi.publicIdentity])

    /// A message from Asha.
    static func incoming(attachments: [Message.Attachment] = [], isDeleted: Bool = false) -> Message {
        Message(
            conversationID: chat.id,
            author: asha.fingerprint,
            direction: .incoming,
            sentDate: at(0),
            body: Message.Body(text: "Hi", attachments: attachments),
            isDeleted: isDeleted
        )
    }

    /// A message the person sent, in `state` for every participant of `conversation`.
    static func outgoing(
        in conversation: Conversation = chat,
        state: DeliveryState = .accepted,
        isDeleted: Bool = false
    ) -> Message {
        Message(
            conversationID: conversation.id,
            author: you.fingerprint,
            direction: .outgoing,
            sentDate: at(0),
            body: Message.Body(text: isDeleted ? "" : "Hi"),
            isDeleted: isDeleted,
            deliveryStates: Dictionary(uniqueKeysWithValues: conversation.participants.map { ($0.fingerprint, state) })
        )
    }
}
