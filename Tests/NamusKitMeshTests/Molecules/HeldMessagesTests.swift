import Foundation
@testable import NamusKitMesh
import Testing

/// How messages waiting for their sender's announce are held, and which goes when there's no more room.
@Suite struct HeldMessagesTests {
    let quietLink = Mesh.LinkID.random()
    let busyLink = Mesh.LinkID.random()
    let quietSender = PeerID(rawValue: 1)
    let busySender = PeerID(rawValue: 2)

    func message(_ id: UInt64, from sender: PeerID, over link: Mesh.LinkID) -> HeldMessages.Message {
        HeldMessages.Message(
            packet: Packet(kind: .message, id: id, timestamp: 0, sender: sender, recipient: nil, hopLimit: 7),
            payload: Data(),
            ingress: link,
            expiry: .seconds(60)
        )
    }

    @Test func aLinkHoldingNoMoreThanItsShareLosesNothingToAFloodOverAnother() {
        var held = HeldMessages(capacity: 4)
        _ = held.hold(message(1, from: quietSender, over: quietLink))
        _ = held.hold(message(2, from: quietSender, over: quietLink))
        for id in UInt64(3) ... 8 {
            _ = held.hold(message(id, from: busySender, over: busyLink))
        }

        #expect(held.count == 4)
        #expect(held.take(from: quietSender).map(\.packet.id) == [1, 2])
        #expect(held.take(from: busySender).map(\.packet.id) == [7, 8], "the flood pushed out its own oldest")
    }

    @Test func amongLinksHoldingAsManyTheOldestMessageGoes() {
        var held = HeldMessages(capacity: 2)
        let thirdLink = Mesh.LinkID.random()
        #expect(held.hold(message(1, from: quietSender, over: quietLink)) == .held)
        #expect(held.hold(message(2, from: busySender, over: busyLink)) == .held)
        #expect(held.hold(message(3, from: busySender, over: thirdLink)) == .heldInPlaceOfOldest(from: quietLink))
        #expect(held.take(from: quietSender).isEmpty)
    }

    @Test func aCopyOfAMessageHeldIsntHeldTwiceButAMessageThatDiffersIs() {
        var held = HeldMessages(capacity: 4)
        let original = message(1, from: quietSender, over: quietLink)
        var forged = original
        forged.packet.body = Data([1])
        #expect(held.hold(original) == .held)
        #expect(held.hold(original) == .copy)
        #expect(held.hold(forged) == .held)
        #expect(held.count == 2)
    }

    @Test func expiredMessagesLeave() {
        var held = HeldMessages(capacity: 4)
        var late = message(2, from: quietSender, over: quietLink)
        late.expiry = .seconds(90)
        _ = held.hold(message(1, from: quietSender, over: quietLink))
        _ = held.hold(late)

        #expect(held.nextExpiry == .seconds(60))
        #expect(held.removeExpired(at: .seconds(60)) == 1)
        #expect(held.nextExpiry == .seconds(90))
    }
}
