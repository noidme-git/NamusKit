import NamusKitChatUI
import NamusKitMessaging
import NamusKitSync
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
        #expect(DeliveryStatus(outgoing("Hi", state: state)) == status)
    }

    @Test("A message from someone else shows no marks")
    func incomingHasNone() {
        #expect(DeliveryStatus(incoming("Hi")) == nil)
    }

    @Test("A message deleted for everyone shows no marks, whatever it reached", arguments: [
        DeliveryState.queued, .accepted, .delivered, .read, .failed(.refused)
    ])
    func deletedHasNone(state: DeliveryState) {
        #expect(DeliveryStatus(outgoing("", state: state, isDeleted: true)) == nil)
    }

    @Test("A message sent to no participant shows no marks")
    func noParticipantHasNone() {
        let alone = Conversation(group: "alone", participants: [])
        #expect(DeliveryStatus(outgoing("Hi", in: alone)) == nil)
    }

    @Test("A group message shows its least advanced member's state")
    func groupShowsTheLeastAdvanced() {
        var message = outgoing("Hi", in: team, state: .read)
        message.deliveryStates[ravi.fingerprint] = .delivered
        #expect(DeliveryStatus(message) == .delivered)
        message.deliveryStates[ravi.fingerprint] = .sending
        #expect(DeliveryStatus(message) == .pending)
    }

    @Test("A group message that failed for one member shows failed, whatever the others reached")
    func groupFailureWins() {
        var message = outgoing("Hi", in: team, state: .read)
        message.deliveryStates[ravi.fingerprint] = .failed(.refused)
        #expect(DeliveryStatus(message) == .failed)
    }
}
