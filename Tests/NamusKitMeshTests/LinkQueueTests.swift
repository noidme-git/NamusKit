import Foundation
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
        let taken4 = queue.enqueue([bytes(5)], urgency: .relayed)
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
    @Test func aPacketIsNewOnlyOnceWithinItsLifetime() {
        var seen = SeenPackets(capacity: 10, lifetime: .seconds(240))
        let isNew1 = seen.insert(1, at: .zero)
        #expect(isNew1)
        let isNew2 = seen.insert(1, at: .seconds(239))
        #expect(!isNew2)
        #expect(seen.contains(1, at: .seconds(239)))
        #expect(!seen.contains(1, at: .seconds(240)))
        let isNew3 = seen.insert(1, at: .seconds(240))
        #expect(isNew3, "remembered for its lifetime only")
    }

    @Test func aFloodPushesOutTheOldestIDs() {
        var seen = SeenPackets(capacity: 3, lifetime: .seconds(240))
        for id in UInt64(1) ... 5 {
            let isNew = seen.insert(id, at: .zero)
            #expect(isNew)
        }
        #expect(seen.count == 3)
        #expect(!seen.contains(1, at: .zero))
        #expect(!seen.contains(2, at: .zero))
        #expect(seen.contains(5, at: .zero))
    }

    @Test func manyInsertionsKeepItBounded() {
        var seen = SeenPackets(capacity: 100, lifetime: .seconds(1))
        for id in UInt64(0) ..< 10_000 {
            _ = seen.insert(id, at: .milliseconds(Int64(id)))
        }
        #expect(seen.count <= 100)
        #expect(seen.contains(9_999, at: .milliseconds(9_999)))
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

    @Test func theHopLimitIsKeptBetweenOneAnd255() {
        #expect(Mesh.Policy(maximumHops: 0).hopLimit == 1)
        #expect(Mesh.Policy(maximumHops: 7).hopLimit == 7)
        #expect(Mesh.Policy(maximumHops: 1_000).hopLimit == 255)
    }
}
