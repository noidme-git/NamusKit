import Foundation
import NamusKitIdentity
@testable import NamusKitMesh
import Testing

/// How a node holds up when a device in range floods it with identities or signed packets: what it holds stays
/// bounded, and the flood can't push out what came over a link holding no more than its share.
@Suite struct NodeFloodTests: TwoNodeTesting {
    let alice = Identity()
    let bob = Identity()
    let aliceLink = Mesh.LinkID.random()
    let bobLink = Mesh.LinkID.random()

    @Test func aFloodOfIdentitiesKeepsThePeerTableBoundedAndNeighboursStay() throws {
        var policy = Mesh.Policy.immediateRelays
        policy.maximumPeers = 8
        var (_, bobNode) = linkedPair(policy: policy)
        for index in 0 ..< 50 {
            let identity = Identity()
            let nonce = Data(repeating: UInt8(index), count: PeerID.nonceLength)
            let peerID = PeerID(verifyingKey: identity.publicIdentity.verifyingKey, nonce: nonce)
            let announce = try forgedAnnounce(
                by: identity,
                claiming: peerID,
                nonce: nonce,
                id: UInt64(index),
                at: moment()
            )
            bobNode.receive(announce, over: bobLink, at: moment())
        }
        #expect(bobNode.peers.count == 8)
        #expect(bobNode.peers.contains { $0.identity == alice.publicIdentity && $0.isNeighbor })
    }

    @Test func aFloodOfSignedPacketsFromOneSenderCannotMakeAnothersPacketNewAgain() throws {
        var (aliceNode, bobNode) = linkedPair()
        var mallory = ScriptedSender()
        try bobNode.receive(mallory.announce(timestamp: moment().timestamp), over: bobLink, at: moment())
        try aliceNode.send(Data("once".utf8), to: nil, at: moment())
        let captured = drain(&aliceNode, aliceLink)
        deliver(captured, to: &bobNode, over: bobLink, at: moment())
        #expect(bobNode.takeOutputs().messages.map(\.payload) == [Data("once".utf8)])
        // Enough of Mallory's own signed broadcasts to fill everything Bob remembers on their own.
        for _ in 0 ..< Node.seenCapacity {
            let broadcast = try mallory.broadcast(Data("x".utf8), timestamp: moment().timestamp)
            bobNode.receive(broadcast, over: bobLink, at: moment())
        }
        #expect(bobNode.takeOutputs().messages.count == Node.seenCapacity)
        deliver(captured, to: &bobNode, over: bobLink, at: moment(.seconds(1)))
        #expect(bobNode.takeOutputs().messages.isEmpty, "Alice's packet is still known: Mallory pushed out its own")
    }

    @Test func identitiesFloodedOverAnotherLinkCannotMakeAPacketNewAgain() throws {
        // An identity leaves the peer table a peer timeout after its last announce, long before its packets' keys
        // expire, so a device in range can flood under ever new ones.
        var policy = Mesh.Policy.immediateRelays
        policy.peerTimeout = policy.announceInterval
        var (aliceNode, bobNode) = linkedPair(policy: policy)
        let malloryLink = Mesh.LinkID.random()
        bobNode.openLink(malloryLink, maximumDatagramLength: 512, at: moment())
        try aliceNode.send(Data("first".utf8), to: nil, at: moment())
        let captured = drain(&aliceNode, aliceLink)
        deliver(captured, to: &bobNode, over: bobLink, at: moment())
        // Alice is chatty: she signs more packets than any one of Mallory's identities will.
        let perIdentity = 8
        for _ in 0 ..< perIdentity + 4 {
            try aliceNode.send(Data("more".utf8), to: nil, at: moment())
        }
        deliver(drain(&aliceNode, aliceLink), to: &bobNode, over: bobLink, at: moment())
        #expect(bobNode.takeOutputs().messages.count == perIdentity + 5)
        // Mallory announces identities in batches a peer timeout apart, so each batch leaves room for the next, and
        // spreads over them enough signed broadcasts to fill what Bob remembers.
        var elapsed = Duration.zero
        var broadcasts = 0
        while broadcasts < Node.seenCapacity {
            for _ in 0 ..< 200 where broadcasts < Node.seenCapacity {
                var sybil = ScriptedSender()
                let now = moment(elapsed)
                try bobNode.receive(sybil.announce(timestamp: now.timestamp), over: malloryLink, at: now)
                for _ in 0 ..< perIdentity {
                    let broadcast = try sybil.broadcast(Data("x".utf8), timestamp: now.timestamp)
                    bobNode.receive(broadcast, over: malloryLink, at: now)
                    broadcasts += 1
                }
            }
            _ = drain(&bobNode, bobLink)
            _ = drain(&bobNode, malloryLink)
            elapsed += policy.peerTimeout + .seconds(1)
            bobNode.advance(to: moment(elapsed))
        }
        #expect(elapsed < policy.packetLifetime, "the replay below is still fresh")
        _ = bobNode.takeOutputs()
        deliver(captured, to: &bobNode, over: malloryLink, at: moment(elapsed))
        #expect(bobNode.takeOutputs().messages.isEmpty, "Alice's link holds less than its share: it lost no keys")
    }

    @Test func junkHeldOverOneLinkCannotPushOutAMessageHeldOverAnother() throws {
        var bobNode = makeNode(bob, seed: 2)
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        let malloryLink = Mesh.LinkID.random()
        bobNode.openLink(malloryLink, maximumDatagramLength: 512, at: moment())
        // Alice's message overtakes her announce, and waits for it.
        var aliceNode = makeNode(alice, seed: 1)
        aliceNode.openLink(aliceLink, maximumDatagramLength: 512, at: moment())
        let announce = drain(&aliceNode, aliceLink)
        try aliceNode.send(Data("hi".utf8), to: nil, at: moment())
        deliver(drain(&aliceNode, aliceLink), to: &bobNode, over: bobLink, at: moment())
        // Mallory sends more messages under a peer ID nobody announced than Bob holds in all.
        var mallory = ScriptedSender()
        for _ in 0 ... Node.maximumHeldMessages {
            let junk = try mallory.broadcast(Data("x".utf8), timestamp: moment().timestamp)
            bobNode.receive(junk, over: malloryLink, at: moment())
        }
        #expect(bobNode.heldMessageCount == Node.maximumHeldMessages)

        deliver(announce, to: &bobNode, over: bobLink, at: moment())
        #expect(bobNode.takeOutputs().messages.map(\.payload) == [Data("hi".utf8)])
    }
}
