import Foundation
import NamusKitIdentity
@testable import NamusKitMesh
import Testing

/// How the packets taken lately are remembered, and what goes first when there's no more room.
@Suite struct SeenPacketsTests {
    let signer = Identity().fingerprint
    let other = Identity().fingerprint
    let link = Mesh.LinkID.random()
    let otherLink = Mesh.LinkID.random()

    func key(_ id: UInt64, sender: UInt64 = 1) -> Packet.Key {
        Packet.Key(sender: PeerID(rawValue: sender), id: id)
    }

    @Test func aPacketIsNewOnlyOnceWithinItsLifetime() {
        var seen = SeenPackets(capacity: 10, lifetime: .seconds(240))
        let isNew1 = seen.insert(key(1), signedBy: signer, over: link, at: .zero)
        #expect(isNew1)
        let isNew2 = seen.insert(key(1), signedBy: signer, over: otherLink, at: .seconds(239))
        #expect(!isNew2, "whichever link the copy came over")
        #expect(seen.contains(key(1), at: .seconds(239)))
        #expect(!seen.contains(key(1), at: .seconds(240)))
        let isNew3 = seen.insert(key(1), signedBy: signer, over: link, at: .seconds(240))
        #expect(isNew3, "remembered for its lifetime only")
    }

    @Test func anotherSendersPacketWithTheSameIDIsNew() {
        var seen = SeenPackets(capacity: 10, lifetime: .seconds(240))
        seen.insert(key(1, sender: 1), signedBy: signer, over: link, at: .zero)
        #expect(!seen.contains(key(1, sender: 2), at: .zero))
    }

    @Test func aFloodPushesOutTheOldestKeys() {
        var seen = SeenPackets(capacity: 3, lifetime: .seconds(240))
        for id in UInt64(1) ... 5 {
            let isNew = seen.insert(key(id), signedBy: signer, over: link, at: .zero)
            #expect(isNew)
        }
        #expect(seen.count == 3)
        #expect(!seen.contains(key(1), at: .zero))
        #expect(!seen.contains(key(2), at: .zero))
        #expect(seen.contains(key(5), at: .zero))
    }

    @Test func aFullSetPushesOutTheOldestKeyOfTheSignerHoldingTheMostOnALink() {
        var seen = SeenPackets(capacity: 4, lifetime: .seconds(240))
        seen.insert(key(1, sender: 2), signedBy: other, over: link, at: .zero)
        for id in UInt64(1) ... 10 {
            seen.insert(key(id), signedBy: signer, over: link, at: .seconds(Int64(id)))
        }
        #expect(seen.count == 4)
        #expect(seen.contains(key(1, sender: 2), at: .seconds(10)), "the flooder pushed out only its own")
        #expect(!seen.contains(key(7), at: .seconds(10)))
        #expect(seen.contains(key(8), at: .seconds(10)))
        #expect(seen.contains(key(10), at: .seconds(10)))
    }

    @Test func aSignerWithNewPeerIDsStillCountsAsOne() {
        var seen = SeenPackets(capacity: 3, lifetime: .seconds(240))
        seen.insert(key(1, sender: 1), signedBy: other, over: link, at: .zero)
        for sender in UInt64(2) ... 6 {
            seen.insert(key(1, sender: sender), signedBy: signer, over: link, at: .seconds(Int64(sender)))
        }
        #expect(seen.contains(key(1, sender: 1), at: .seconds(6)))
        #expect(seen.contains(key(1, sender: 6), at: .seconds(6)))
        #expect(!seen.contains(key(1, sender: 4), at: .seconds(6)))
    }

    @Test func aFloodUnderNewIdentitiesLeavesLinksWithinTheirShareAlone() {
        var seen = SeenPackets(capacity: 6, lifetime: .seconds(240))
        // Two packets from a chatty neighbour, and one of this device's own: within their shares of two.
        seen.insert(key(1), signedBy: signer, over: link, at: .zero)
        seen.insert(key(2), signedBy: signer, over: link, at: .zero)
        seen.insert(key(3), signedBy: other, over: nil, at: .zero)
        // A new identity for every packet: each signs fewer than the neighbour did.
        for id in UInt64(100) ..< 120 {
            seen.insert(key(id, sender: id), signedBy: Identity().fingerprint, over: otherLink, at: .seconds(1))
        }
        #expect(seen.count == 6)
        #expect(seen.contains(key(1), at: .seconds(1)), "the oldest key over another link")
        #expect(seen.contains(key(2), at: .seconds(1)))
        #expect(seen.contains(key(3), at: .seconds(1)), "this device's own count against no link")
        #expect(seen.contains(key(119, sender: 119), at: .seconds(1)))
        #expect(!seen.contains(key(116, sender: 116), at: .seconds(1)))
    }

    @Test func aFullSetTakesFromTheLinkHoldingTheMost() {
        var seen = SeenPackets(capacity: 4, lifetime: .seconds(240))
        seen.insert(key(1), signedBy: signer, over: link, at: .zero)
        seen.insert(key(2), signedBy: other, over: otherLink, at: .seconds(1))
        seen.insert(key(3), signedBy: other, over: otherLink, at: .seconds(2))
        seen.insert(key(4), signedBy: other, over: nil, at: .seconds(3))
        seen.insert(key(5), signedBy: signer, over: link, at: .seconds(4))
        #expect(!seen.contains(key(2), at: .seconds(4)), "of two links holding two, it came to hold two first")
        #expect(seen.contains(key(1), at: .seconds(4)))
        seen.insert(key(6), signedBy: signer, over: link, at: .seconds(5))
        #expect(!seen.contains(key(1), at: .seconds(5)), "now its link holds the most")
        #expect(seen.contains(key(3), at: .seconds(5)))
        #expect(seen.contains(key(4), at: .seconds(5)))
    }

    @Test func aFloodTrimsABusyLinkOnlyDownToItsOwnCountAndAQuietLinkLosesNothing() {
        var seen = SeenPackets(capacity: 12, lifetime: .seconds(240))
        let quiet = Identity().fingerprint
        let floodLink = Mesh.LinkID.random()
        // A busy link holding ten of the twelve, eight of them from one chatty signer, and a quiet link holding two.
        for id in UInt64(1) ... 8 {
            seen.insert(key(id), signedBy: signer, over: link, at: .zero)
        }
        seen.insert(key(9, sender: 2), signedBy: other, over: link, at: .zero)
        seen.insert(key(10, sender: 2), signedBy: other, over: link, at: .zero)
        seen.insert(key(1, sender: 3), signedBy: quiet, over: otherLink, at: .zero)
        seen.insert(key(2, sender: 3), signedBy: quiet, over: otherLink, at: .zero)
        // A flood over a third link, a new identity for every packet.
        for id in UInt64(100) ..< 120 {
            seen.insert(key(id, sender: id), signedBy: Identity().fingerprint, over: floodLink, at: .seconds(1))
        }
        let now = Duration.seconds(1)
        #expect(seen.count == 12)
        #expect(seen.contains(key(1, sender: 3), at: now), "the quiet link holds less than its share of four")
        #expect(seen.contains(key(2, sender: 3), at: now))
        let chattyLeft = (UInt64(1) ... 8).filter { seen.contains(key($0), at: now) }
        let otherLeft = (UInt64(9) ... 10).filter { seen.contains(key($0, sender: 2), at: now) }
        let floodLeft = (UInt64(100) ..< 120).filter { seen.contains(key($0, sender: $0), at: now) }
        #expect(chattyLeft + otherLeft == [6, 7, 8, 9, 10], "down to the flood's count, the chattiest's oldest first")
        #expect(floodLeft == [115, 116, 117, 118, 119], "then the flood pushes out its own")
    }

    @Test func expiredKeysLeaveBeforeAnyIsPushedOut() {
        var seen = SeenPackets(capacity: 2, lifetime: .seconds(10))
        seen.insert(key(1), signedBy: signer, over: link, at: .zero)
        seen.insert(key(2), signedBy: signer, over: link, at: .seconds(1))
        seen.insert(key(3), signedBy: other, over: otherLink, at: .seconds(10))
        #expect(seen.count == 2)
        #expect(seen.contains(key(2), at: .seconds(10)))
        #expect(seen.contains(key(3), at: .seconds(10)))
        let isNew = seen.insert(key(1), signedBy: signer, over: link, at: .seconds(10))
        #expect(isNew, "it expired")
    }

    @Test func manyInsertionsKeepItBounded() {
        var seen = SeenPackets(capacity: 100, lifetime: .seconds(1))
        for id in UInt64(0) ..< 10_000 {
            seen.insert(key(id), signedBy: signer, over: link, at: .milliseconds(Int64(id)))
        }
        #expect(seen.count <= 100)
        #expect(seen.contains(key(9_999), at: .milliseconds(9_999)))
    }

    @Test func aFloodAtOneInstantKeepsItsExpiryQueueWithinTwiceTheCapacity() {
        var seen = SeenPackets(capacity: 100, lifetime: .seconds(240))
        for id in UInt64(0) ..< 10_000 {
            seen.insert(key(id), signedBy: signer, over: link, at: .zero)
        }
        #expect(seen.count == 100)
        #expect(seen.queuedInsertionCount <= 200, "keys pushed out don't stay queued until they'd have expired")
        #expect(seen.contains(key(9_999), at: .zero))
        #expect(!seen.contains(key(9_899), at: .zero))
    }

    @Test func expiryStillTakesTheOldestKeysFirstAfterTheQueueIsCleared() {
        var seen = SeenPackets(capacity: 4, lifetime: .seconds(10))
        seen.insert(key(1), signedBy: signer, over: link, at: .zero)
        seen.insert(key(2), signedBy: other, over: link, at: .seconds(1))
        for id in UInt64(100) ..< 120 {
            seen.insert(key(id), signedBy: signer, over: otherLink, at: .seconds(2))
        }
        #expect(seen.queuedInsertionCount <= 8)
        #expect(seen.count == 4)
        #expect(seen.contains(key(1), at: .seconds(9)))
        #expect(seen.contains(key(118), at: .seconds(9)))
        seen.insert(key(200), signedBy: other, over: link, at: .seconds(10))
        #expect(seen.count == 4, "key 1 expired")
        #expect(!seen.contains(key(1), at: .seconds(10)))
        #expect(seen.contains(key(2), at: .seconds(10)))
        seen.insert(key(201), signedBy: other, over: link, at: .seconds(11))
        #expect(seen.count == 4, "key 2 expired")
        #expect(seen.contains(key(119), at: .seconds(11)))
        seen.insert(key(202), signedBy: other, over: link, at: .seconds(12))
        #expect(seen.count == 3, "the flood's keys expired")
        #expect(!seen.contains(key(119), at: .seconds(12)))
        #expect(seen.contains(key(200), at: .seconds(12)))
    }
}
