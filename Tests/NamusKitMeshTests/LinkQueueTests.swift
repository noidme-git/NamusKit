import Foundation
import NamusKitIdentity
@testable import NamusKitMesh
import Testing

@Suite struct LinkQueueTests {
    func bytes(_ tag: UInt8, count: Int = 10) -> Data {
        Data(repeating: tag, count: count)
    }

    func drain(_ queue: inout LinkQueue) -> [UInt8] {
        var tags: [UInt8] = []
        while let datagram = queue.dequeue() {
            tags.append(datagram[0])
        }
        return tags
    }

    @Test func moreUrgentWritesGoFirstAndOneUrgencyKeepsItsOrder() {
        var queue = LinkQueue(capacity: 1_000)
        let taken1 = queue.enqueue([bytes(1)], urgency: .relayed)
        #expect(taken1)
        let taken2 = queue.enqueue([bytes(2)], urgency: .local)
        #expect(taken2)
        let taken3 = queue.enqueue([bytes(3)], urgency: .relayed)
        #expect(taken3)
        let taken4 = queue.enqueue([bytes(4)], urgency: .control)
        #expect(taken4)
        let taken5 = queue.enqueue([bytes(5)], urgency: .local)
        #expect(taken5)
        let datagrams = drain(&queue)
        #expect(datagrams == [4, 2, 5, 1, 3])
        #expect(queue.isEmpty)
        #expect(queue.byteCount == 0)
    }

    @Test func nothingGoesAheadOfAPacketWhoseFragmentsHaveStarted() {
        var queue = LinkQueue(capacity: 1_000)
        let taken1 = queue.enqueue([bytes(1), bytes(2), bytes(3)], urgency: .relayed)
        #expect(taken1)
        let next = queue.dequeue()
        #expect(next?.first == 1)
        let taken2 = queue.enqueue([bytes(9)], urgency: .control)
        #expect(taken2)
        let datagrams = drain(&queue)
        #expect(datagrams == [2, 3, 9])
    }

    @Test func aFullQueueDropsRelaysThatHaveNotStartedForMoreUrgentWrites() {
        var queue = LinkQueue(capacity: 30)
        let taken1 = queue.enqueue([bytes(1)], urgency: .relayed)
        #expect(taken1)
        let taken2 = queue.enqueue([bytes(2)], urgency: .relayed)
        #expect(taken2)
        let taken3 = queue.enqueue([bytes(3)], urgency: .relayed)
        #expect(taken3)
        let taken4 = queue.enqueue([bytes(4, count: 15)], urgency: .local)
        #expect(taken4)
        #expect(queue.byteCount <= 30)
        let datagrams = drain(&queue)
        #expect(datagrams == [4, 1])
    }

    @Test func aFullQueueRefusesWhatOnlyEquallyOrMoreUrgentWritesCouldMakeRoomFor() {
        var queue = LinkQueue(capacity: 30)
        let taken1 = queue.enqueue([bytes(1), bytes(2)], urgency: .local)
        #expect(taken1)
        let next = queue.dequeue()
        #expect(next?.first == 1)
        let taken2 = queue.enqueue([bytes(3)], urgency: .local)
        #expect(taken2)
        let taken3 = queue.enqueue([bytes(4, count: 15)], urgency: .control)
        #expect(!taken3, "the started packet stays, and local isn't dropped")
        // 20 of the 30 bytes are queued: a relay one byte too big for the rest finds nothing it may drop.
        let taken4 = queue.enqueue([bytes(5, count: 11)], urgency: .relayed)
        #expect(!taken4)
        let datagrams = drain(&queue)
        #expect(datagrams == [2, 3])
    }

    @Test func aPacketIsTakenOrRefusedWhole() {
        var queue = LinkQueue(capacity: 25)
        let taken1 = queue.enqueue([bytes(1), bytes(2), bytes(3)], urgency: .control)
        #expect(!taken1, "larger than the whole queue")
        #expect(queue.isEmpty)
        let taken2 = queue.enqueue([bytes(1), bytes(2)], urgency: .local)
        #expect(taken2)
        let taken3 = queue.enqueue([bytes(3), bytes(4)], urgency: .local)
        #expect(!taken3)
        let datagrams = drain(&queue)
        #expect(datagrams == [1, 2])
        let taken4 = queue.enqueue([], urgency: .local)
        #expect(!taken4, "nothing to queue")
    }

    @Test func removingAllEmptiesTheQueue() {
        var queue = LinkQueue(capacity: 100)
        _ = queue.enqueue([bytes(1), bytes(2)], urgency: .local)
        queue.removeAll()
        #expect(queue.isEmpty)
        #expect(queue.byteCount == 0)
        let next = queue.dequeue()
        #expect(next == nil)
    }
}

@Suite struct SeenPacketsTests {
    let signer = Identity().fingerprint
    let other = Identity().fingerprint

    func key(_ id: UInt64, sender: UInt64 = 1) -> Packet.Key {
        Packet.Key(sender: PeerID(rawValue: sender), id: id)
    }

    @Test func aPacketIsNewOnlyOnceWithinItsLifetime() {
        var seen = SeenPackets(capacity: 10, lifetime: .seconds(240))
        let isNew1 = seen.insert(key(1), signedBy: signer, at: .zero)
        #expect(isNew1)
        let isNew2 = seen.insert(key(1), signedBy: signer, at: .seconds(239))
        #expect(!isNew2)
        #expect(seen.contains(key(1), at: .seconds(239)))
        #expect(!seen.contains(key(1), at: .seconds(240)))
        let isNew3 = seen.insert(key(1), signedBy: signer, at: .seconds(240))
        #expect(isNew3, "remembered for its lifetime only")
    }

    @Test func anotherSendersPacketWithTheSameIDIsNew() {
        var seen = SeenPackets(capacity: 10, lifetime: .seconds(240))
        seen.insert(key(1, sender: 1), signedBy: signer, at: .zero)
        #expect(!seen.contains(key(1, sender: 2), at: .zero))
    }

    @Test func aFloodPushesOutTheOldestKeys() {
        var seen = SeenPackets(capacity: 3, lifetime: .seconds(240))
        for id in UInt64(1) ... 5 {
            let isNew = seen.insert(key(id), signedBy: signer, at: .zero)
            #expect(isNew)
        }
        #expect(seen.count == 3)
        #expect(!seen.contains(key(1), at: .zero))
        #expect(!seen.contains(key(2), at: .zero))
        #expect(seen.contains(key(5), at: .zero))
    }

    @Test func aFullSetPushesOutTheOldestKeyOfTheSignerHoldingTheMost() {
        var seen = SeenPackets(capacity: 4, lifetime: .seconds(240))
        seen.insert(key(1, sender: 2), signedBy: other, at: .zero)
        for id in UInt64(1) ... 10 {
            seen.insert(key(id), signedBy: signer, at: .seconds(Int64(id)))
        }
        #expect(seen.count == 4)
        #expect(seen.contains(key(1, sender: 2), at: .seconds(10)), "the flooder pushed out only its own")
        #expect(!seen.contains(key(7), at: .seconds(10)))
        #expect(seen.contains(key(8), at: .seconds(10)))
        #expect(seen.contains(key(10), at: .seconds(10)))
    }

    @Test func aSignerWithNewPeerIDsStillCountsAsOne() {
        var seen = SeenPackets(capacity: 3, lifetime: .seconds(240))
        seen.insert(key(1, sender: 1), signedBy: other, at: .zero)
        for sender in UInt64(2) ... 6 {
            seen.insert(key(1, sender: sender), signedBy: signer, at: .seconds(Int64(sender)))
        }
        #expect(seen.contains(key(1, sender: 1), at: .seconds(6)))
        #expect(seen.contains(key(1, sender: 6), at: .seconds(6)))
        #expect(!seen.contains(key(1, sender: 4), at: .seconds(6)))
    }

    @Test func expiredKeysLeaveBeforeAnyIsPushedOut() {
        var seen = SeenPackets(capacity: 2, lifetime: .seconds(10))
        seen.insert(key(1), signedBy: signer, at: .zero)
        seen.insert(key(2), signedBy: signer, at: .seconds(1))
        seen.insert(key(3), signedBy: other, at: .seconds(10))
        #expect(seen.count == 2)
        #expect(seen.contains(key(2), at: .seconds(10)))
        #expect(seen.contains(key(3), at: .seconds(10)))
        let isNew = seen.insert(key(1), signedBy: signer, at: .seconds(10))
        #expect(isNew, "it expired")
    }

    @Test func manyInsertionsKeepItBounded() {
        var seen = SeenPackets(capacity: 100, lifetime: .seconds(1))
        for id in UInt64(0) ..< 10_000 {
            seen.insert(key(id), signedBy: signer, at: .milliseconds(Int64(id)))
        }
        #expect(seen.count <= 100)
        #expect(seen.contains(key(9_999), at: .milliseconds(9_999)))
    }
}

@Suite struct PolicyTests {
    @Test func fewNeighboursAlwaysRelayAndManyRelayByChance() {
        let policy = Mesh.Policy(minimumRelayProbability: 0.4)
        #expect(policy.relayProbability(neighborCount: 0) == 1)
        #expect(policy.relayProbability(neighborCount: 3) == 1)
        #expect(policy.relayProbability(neighborCount: 5) == 0.5)
        #expect(policy.relayProbability(neighborCount: 21) == 0.4, "never below the minimum")
    }

    @Test func theMinimumIsKeptBetweenZeroAndOne() {
        #expect(Mesh.Policy(minimumRelayProbability: 7).relayProbability(neighborCount: 30) == 1)
        #expect(Mesh.Policy(minimumRelayProbability: -1).relayProbability(neighborCount: 21) == 0.1)
    }

    @Test func valuesOutsideTheirBoundsAreHeldToThem() {
        let policy = Mesh.Policy(
            announceInterval: .zero,
            peerTimeout: .seconds(-5),
            peerIDLifetime: .milliseconds(1),
            packetLifetime: .zero,
            relayDelay: .milliseconds(-50) ... .milliseconds(-10),
            minimumRelayProbability: 3,
            fragmentTimeout: .zero,
            maximumMessageLength: -1,
            linkQueueCapacity: 10,
            maximumPeers: 0
        ).bounded()
        #expect(policy.announceInterval == .seconds(1))
        #expect(policy.peerTimeout == .seconds(1), "never shorter than the announce interval")
        #expect(policy.peerIDLifetime == .seconds(1))
        #expect(policy.packetLifetime == .seconds(1))
        #expect(policy.relayDelay == .zero ... .zero)
        #expect(policy.minimumRelayProbability == 1)
        #expect(policy.fragmentTimeout == .seconds(1))
        #expect(policy.maximumMessageLength == 0)
        #expect(policy.linkQueueCapacity == 512)
        #expect(policy.maximumPeers == 1)
    }

    @Test func valuesWithinTheirBoundsAreKept() {
        #expect(Mesh.Policy.standard.bounded() == .standard)
        var policy = Mesh.Policy.standard
        policy.announceInterval = .seconds(30)
        policy.peerTimeout = .seconds(20)
        policy.peerIDLifetime = nil
        let bounded = policy.bounded()
        #expect(bounded.peerTimeout == .seconds(30))
        #expect(bounded.peerIDLifetime == nil)
    }

    @Test func aNodeHoldsItsPolicyToItsBounds() {
        var policy = Mesh.Policy.standard
        policy.announceInterval = .zero
        let node = Node(
            identity: Identity(),
            announcement: Data(),
            policy: policy,
            random: SystemRandomNumberGenerator(),
            log: .disabled
        )
        #expect(node.policy.announceInterval == .seconds(1))
    }

    @Test func theHopLimitIsKeptBetweenOneAnd255() {
        #expect(Mesh.Policy(maximumHops: 0).hopLimit == 1)
        #expect(Mesh.Policy(maximumHops: 7).hopLimit == 7)
        #expect(Mesh.Policy(maximumHops: 1_000).hopLimit == 255)
    }
}
