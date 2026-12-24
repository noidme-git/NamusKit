import Foundation
import NamusKitChatUI
import NamusKitIdentity
import NamusKitMessaging
import NamusKitSync
import NamusKitUI
import Testing
@testable import NamusKitChatMessaging

/// The marks a message shows, read from the delivery state NamusKitMessaging keeps for it.
struct DeliveryStatusTests {
    /// A message in a conversation with zebra, sent from here or by zebra, whose recipients have got as far as
    /// `states`.
    func message(
        _ direction: Message.Direction,
        states: [DeliveryState],
        isDeleted: Bool = false
    ) throws -> Message {
        let recipients = [Cast.zebra, Cast.yak, Cast.xerus].map(\.fingerprint)
        return Message(
            id: try #require(Message.ID(rawValue: "m1")),
            conversationID: .direct(Cast.zebra.fingerprint),
            author: direction == .outgoing ? Cast.you.fingerprint : Cast.zebra.fingerprint,
            direction: direction,
            sentDate: startDate,
            body: Message.Body(text: isDeleted ? "" : "Gate at noon"),
            isDeleted: isDeleted,
            deliveryStates: Dictionary(uniqueKeysWithValues: zip(recipients, states))
        )
    }

    /// The marks `message` shows as the screens read it.
    func status(of message: Message) -> DeliveryStatus? {
        MessageRecord(message, offerKind: Message.Offer.defaultKind).status
    }

    @Test(
        "A message sent from here shows the marks of how far it got",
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
    func outgoingMarks(state: DeliveryState, marks: DeliveryStatus) throws {
        #expect(status(of: try message(.outgoing, states: [state])) == marks)
    }

    @Test("A group message shows the marks of its least advanced member, and of a failure first")
    func groupMarks() throws {
        #expect(status(of: try message(.outgoing, states: [.read, .delivered, .accepted])) == .sent)
        #expect(status(of: try message(.outgoing, states: [.read, .failed(.refused)])) == .failed)
    }

    /// The message from someone else holds a state, so only its direction leaves it without marks.
    @Test("No marks for a message from someone else, one deleted for everyone, or one sent to nobody")
    func noMarks() throws {
        #expect(status(of: try message(.incoming, states: [.delivered])) == nil)
        #expect(status(of: try message(.outgoing, states: [.delivered], isDeleted: true)) == nil)
        #expect(status(of: try message(.outgoing, states: [])) == nil)
    }
}
