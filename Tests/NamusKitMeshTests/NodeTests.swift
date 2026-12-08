import Foundation
import NamusKitIdentity
@testable import NamusKitMesh
import Testing

/// How a node takes announces and link proofs: who it believes, and what it refuses.
@Suite struct NodeAnnounceTests: TwoNodeTesting {
    let alice = Identity()
    let bob = Identity()
    let aliceLink = Mesh.LinkID.random()
    let bobLink = Mesh.LinkID.random()

    @Test func linkedNodesKnowEachOtherAsNeighbours() throws {
        var (aliceNode, bobNode) = linkedPair()
        let peer = try #require(bobNode.peers.first)
        #expect(bobNode.peers.count == 1)
        #expect(peer.identity == alice.publicIdentity)
        #expect(peer.announcement == Data("Alice".utf8))
        #expect(peer.hopCount == 1)
        #expect(peer.isNeighbor)
        #expect(aliceNode.peers.map(\.identity) == [bob.publicIdentity])
        #expect(aliceNode.peers.first?.isNeighbor == true)
        let outputs1 = aliceNode.takeOutputs()
        #expect(outputs1.peersChanged)
        let outputs2 = bobNode.takeOutputs()
        #expect(outputs2.peersChanged)
    }

    @Test func anAnnounceWithABadSignatureIsDropped() throws {
        var aliceNode = makeNode(alice, seed: 1)
        var bobNode = makeNode(bob, seed: 2)
        aliceNode.openLink(aliceLink, maximumDatagramLength: 512, at: moment())
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        var datagram = try #require(drain(&aliceNode, aliceLink).last, "the challenge, then the announce")
        datagram[datagram.count - 1] ^= 1
        bobNode.receive(datagram, over: bobLink, at: moment())
        #expect(bobNode.peers.isEmpty)
    }

    @Test func aThirdIdentityCannotClaimAPeerIDBeforeItsHolderAnnounces() throws {
        var aliceNode = makeNode(alice, announcement: Data("Alice".utf8), seed: 1)
        var bobNode = makeNode(bob, seed: 2)
        aliceNode.openLink(aliceLink, maximumDatagramLength: 512, at: moment())
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        // Mallory signs an announce for Alice's new peer ID and gets it to Bob before Alice's own.
        let mallory = Identity()
        let claim = try forgedAnnounce(by: mallory, claiming: aliceNode.peerID, at: moment())
        bobNode.receive(claim, over: bobLink, at: moment())
        #expect(bobNode.peers.isEmpty, "the ID isn't derived from Mallory's key")
        exchange(&aliceNode, aliceLink, &bobNode, bobLink, at: moment())
        #expect(bobNode.peers.map(\.identity) == [alice.publicIdentity])
        try aliceNode.send(Data("still me".utf8), to: nil, at: moment())
        deliver(drain(&aliceNode, aliceLink), to: &bobNode, over: bobLink, at: moment())
        let outputs = bobNode.takeOutputs()
        #expect(outputs.messages.map(\.sender) == [alice.publicIdentity])
    }

    @Test func anAnnounceWhoseNonceDoesNotGiveItsPeerIDIsDropped() throws {
        var bobNode = makeNode(bob, seed: 2)
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        let nonce = Data(repeating: 1, count: PeerID.nonceLength)
        let honestID = PeerID(verifyingKey: alice.publicIdentity.verifyingKey, nonce: nonce)
        let wrongID = PeerID(rawValue: honestID.rawValue ^ 1)
        let wrong = try forgedAnnounce(by: alice, claiming: wrongID, nonce: nonce, id: 1, at: moment())
        bobNode.receive(wrong, over: bobLink, at: moment())
        #expect(bobNode.peers.isEmpty)
        let honest = try forgedAnnounce(by: alice, claiming: honestID, nonce: nonce, id: 2, at: moment())
        bobNode.receive(honest, over: bobLink, at: moment())
        #expect(bobNode.peers.map(\.identity) == [alice.publicIdentity])
    }

    @Test func anAnnounceReplayedWithNoHopsDoesNotTieALinkToItsSender() throws {
        var aliceNode = makeNode(alice, seed: 1)
        aliceNode.openLink(aliceLink, maximumDatagramLength: 512, at: moment())
        let aliceAnnounce = try #require(drain(&aliceNode, aliceLink).last)
        // Mallory's link to Bob: Mallory passes Alice's announce on as it came, its hop count still 0.
        var bobNode = makeNode(bob, seed: 2)
        let malloryLink = Mesh.LinkID.random()
        let otherLink = Mesh.LinkID.random()
        bobNode.openLink(malloryLink, maximumDatagramLength: 512, at: moment())
        bobNode.openLink(otherLink, maximumDatagramLength: 512, at: moment())
        _ = drain(&bobNode, malloryLink)
        _ = drain(&bobNode, otherLink)
        bobNode.receive(aliceAnnounce, over: malloryLink, at: moment())
        let peer = try #require(bobNode.peers.first { $0.identity == alice.publicIdentity })
        #expect(!peer.isNeighbor, "Alice never answered the challenge on Mallory's link")
        #expect(peer.hopCount == 2)
        #expect(bobNode.links[malloryLink]?.peer == nil)
        // A message for Alice doesn't go over Mallory's link alone.
        _ = drain(&bobNode, otherLink)
        try bobNode.send(Data("for Alice".utf8), to: alice.fingerprint, at: moment())
        let sent = drain(&bobNode, otherLink)
        #expect(!sent.isEmpty)
    }

    @Test func aLinkIsTiedOnlyToTheIdentityThatAnswersItsOwnChallenge() throws {
        var bobNode = makeNode(bob, seed: 2)
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        _ = drain(&bobNode, bobLink)
        // Mallory answers a challenge of her own making rather than the one Bob sent.
        let mallory = Identity()
        let otherChallenge = LinkChallenge(nonce: Data(repeating: 9, count: LinkChallenge.nonceLength))
        let wrongProof = try LinkProof(answering: otherChallenge, as: mallory)
        bobNode.receive(Datagram.packet(wrongProof.encoded()).encoded(), over: bobLink, at: moment())
        #expect(bobNode.links[bobLink]?.peer == nil)
        let challenge = try #require(bobNode.links[bobLink]?.challenge)
        let proof = try LinkProof(answering: challenge, as: mallory)
        bobNode.receive(Datagram.packet(proof.encoded()).encoded(), over: bobLink, at: moment())
        #expect(bobNode.links[bobLink]?.peer == mallory.fingerprint)
    }

    @Test func aNodeAnswersOneChallengePerLink() {
        var bobNode = makeNode(bob, seed: 2)
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        _ = drain(&bobNode, bobLink)
        for byte in UInt8(0) ..< 5 {
            let challenge = LinkChallenge(nonce: Data(repeating: byte, count: LinkChallenge.nonceLength))
            bobNode.receive(Datagram.packet(challenge.encoded()).encoded(), over: bobLink, at: moment())
        }
        let proofs = drain(&bobNode, bobLink)
        #expect(proofs.count == 1)
    }

    @Test func aNodeIgnoresAnnouncesOfItsOwnIdentity() throws {
        var (_, bobNode) = linkedPair()
        let nonce = Data(repeating: 3, count: PeerID.nonceLength)
        let echoID = PeerID(verifyingKey: bob.publicIdentity.verifyingKey, nonce: nonce)
        let echo = try forgedAnnounce(by: bob, claiming: echoID, nonce: nonce, id: 5, at: moment())
        bobNode.receive(echo, over: bobLink, at: moment())
        #expect(bobNode.peers.map(\.identity) == [alice.publicIdentity])
    }

    @Test func aNewAnnouncementReachesPeersAtOnce() throws {
        var (aliceNode, bobNode) = linkedPair()
        _ = bobNode.takeOutputs()
        try aliceNode.setAnnouncement(Data("Alice B.".utf8), at: moment(.seconds(1)))
        deliver(drain(&aliceNode, aliceLink), to: &bobNode, over: bobLink, at: moment(.seconds(1)))
        #expect(bobNode.peers.first?.announcement == Data("Alice B.".utf8))
        let outputs = bobNode.takeOutputs()
        #expect(outputs.peersChanged)
    }

    @Test func anAnnouncementLongerThanTheMaximumIsRefused() {
        var (aliceNode, _) = linkedPair()
        #expect(throws: MeshError.payloadTooLarge(length: 513, maximum: 512)) {
            try aliceNode.setAnnouncement(.pattern(count: 513), at: moment())
        }
    }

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
}

/// How a node changes its peer ID, and how peers follow.
@Suite struct NodePeerIDTests: TwoNodeTesting {
    let alice = Identity()
    let bob = Identity()
    let aliceLink = Mesh.LinkID.random()
    let bobLink = Mesh.LinkID.random()

    @Test func aPeerIDIsDerivedFromTheKeyAndANewNonceEachTime() {
        var policy = Mesh.Policy.immediateRelays
        policy.peerIDLifetime = .seconds(600)
        var node = makeNode(alice, policy: policy, seed: 1)
        let first = node.peerID
        #expect(first == PeerID(verifyingKey: alice.publicIdentity.verifyingKey, nonce: node.peerIDNonce))
        node.advance(to: moment(.seconds(600)))
        #expect(node.peerID != first)
        #expect(node.peerID == PeerID(verifyingKey: alice.publicIdentity.verifyingKey, nonce: node.peerIDNonce))
    }

    @Test func aNodeTakesANewPeerIDEveryLifetimeAndPeersFollow() throws {
        var policy = Mesh.Policy.immediateRelays
        policy.peerIDLifetime = .seconds(600)
        var (aliceNode, bobNode) = linkedPair(policy: policy)
        let firstID = aliceNode.peerID
        // Bob sends to Alice's first ID; Alice changes it before the message arrives.
        try bobNode.send(Data("to the old ID".utf8), to: alice.fingerprint, at: moment(.seconds(599)))
        let inFlight = drain(&bobNode, bobLink)
        aliceNode.advance(to: moment(.seconds(600)))
        #expect(aliceNode.peerID != firstID)
        deliver(inFlight, to: &aliceNode, over: aliceLink, at: moment(.seconds(600)))
        let outputs1 = aliceNode.takeOutputs()
        #expect(outputs1.messages.map(\.payload) == [Data("to the old ID".utf8)])
        // Alice's new announce went out at once; Bob follows it.
        deliver(drain(&aliceNode, aliceLink), to: &bobNode, over: bobLink, at: moment(.seconds(600)))
        #expect(bobNode.peers.count == 1)
        try bobNode.send(Data("to the new ID".utf8), to: alice.fingerprint, at: moment(.seconds(601)))
        deliver(drain(&bobNode, bobLink), to: &aliceNode, over: aliceLink, at: moment(.seconds(601)))
        let outputs2 = aliceNode.takeOutputs()
        #expect(outputs2.messages.map(\.payload) == [Data("to the new ID".utf8)])
    }

    @Test func anOlderAnnounceArrivingLateDoesNotMoveAPeerBack() throws {
        var policy = Mesh.Policy.immediateRelays
        policy.peerIDLifetime = .seconds(600)
        policy.packetLifetime = .seconds(3_600)
        var aliceNode = makeNode(alice, policy: policy, seed: 1)
        var bobNode = makeNode(bob, policy: policy, seed: 2)
        let aliceSecondLink = Mesh.LinkID.random()
        let bobSecondLink = Mesh.LinkID.random()
        aliceNode.openLink(aliceLink, maximumDatagramLength: 512, at: moment())
        aliceNode.openLink(aliceSecondLink, maximumDatagramLength: 512, at: moment())
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        deliver(drain(&aliceNode, aliceLink), to: &bobNode, over: bobLink, at: moment())
        // The announce on the second link is held up, as on a slow path, until after Alice changes her ID.
        let delayed = drain(&aliceNode, aliceSecondLink)
        aliceNode.advance(to: moment(.seconds(600)))
        deliver(drain(&aliceNode, aliceLink), to: &bobNode, over: bobLink, at: moment(.seconds(600)))
        bobNode.openLink(bobSecondLink, maximumDatagramLength: 512, at: moment(.seconds(601)))
        deliver(delayed, to: &bobNode, over: bobSecondLink, at: moment(.seconds(601)))
        // Past the time Alice still takes packets for her first ID, Bob's message reaches her only at the new one.
        try bobNode.send(Data("to the new ID".utf8), to: alice.fingerprint, at: moment(.seconds(700)))
        deliver(drain(&bobNode, bobLink), to: &aliceNode, over: aliceLink, at: moment(.seconds(700)))
        let outputs = aliceNode.takeOutputs()
        #expect(outputs.messages.map(\.payload) == [Data("to the new ID".utf8)])
    }

    @Test func timestampsNeverGoBackWhileTheClockDoesALittle() {
        var node = makeNode(alice, seed: 1)
        let ahead = Moment(elapsed: .zero, date: testStartDate.addingTimeInterval(60))
        let first = node.nextTimestamp(at: ahead)
        let corrected = Moment(elapsed: .seconds(1), date: testStartDate.addingTimeInterval(1))
        let second = node.nextTimestamp(at: corrected)
        #expect(second == first + 1)
        let farBack = Moment(elapsed: .seconds(2), date: testStartDate.addingTimeInterval(-3_600))
        let third = node.nextTimestamp(at: farBack)
        #expect(third == farBack.timestamp, "a clock far behind takes over at once")
    }
}

/// What a node does as links open, close and stop.
@Suite struct NodeLinkTests: TwoNodeTesting {
    let alice = Identity()
    let bob = Identity()
    let aliceLink = Mesh.LinkID.random()
    let bobLink = Mesh.LinkID.random()

    @Test func aPeerWhoseOnlyLinkClosesStaysUntilThePeerTimeout() throws {
        var (_, bobNode) = linkedPair()
        _ = bobNode.takeOutputs()
        bobNode.closeLink(bobLink, at: moment(.seconds(1)))
        let peer = try #require(bobNode.peers.first)
        #expect(!peer.isNeighbor)
        #expect(peer.hopCount == 2)
        let outputs = bobNode.takeOutputs()
        #expect(outputs.peersChanged)
        let timeout = Mesh.Policy.standard.peerTimeout
        bobNode.advance(to: moment(.seconds(1) + timeout - .milliseconds(1)))
        #expect(bobNode.peers.count == 1)
        bobNode.advance(to: moment(.seconds(1) + timeout))
        #expect(bobNode.peers.isEmpty)
    }

    @Test func whenTheRadioGoesOffEveryPeerLeavesAtOnce() {
        var (aliceNode, _) = linkedPair()
        _ = aliceNode.takeOutputs()
        aliceNode.closeAllLinks(at: moment(.seconds(1)))
        #expect(aliceNode.peers.isEmpty)
        let outputs = aliceNode.takeOutputs()
        #expect(outputs.peersChanged)
    }

    @Test func aLinkTooShortForFragmentsIsIgnored() {
        var aliceNode = makeNode(alice, seed: 1)
        let tiny = Mesh.LinkID.random()
        aliceNode.openLink(tiny, maximumDatagramLength: Datagram.fragmentHeaderLength, at: moment())
        #expect(aliceNode.nextDatagram(for: tiny) == nil)
        #expect(throws: MeshError.notConnected) { try aliceNode.send(Data([1]), to: nil, at: moment()) }
    }

    @Test func stoppingForgetsEverything() throws {
        var (aliceNode, _) = linkedPair()
        _ = aliceNode.takeOutputs()
        aliceNode.stop()
        #expect(!aliceNode.isRunning)
        #expect(aliceNode.peers.isEmpty)
        #expect(aliceNode.nextDeadline == nil)
        let outputs = aliceNode.takeOutputs()
        #expect(outputs.peersChanged)
        #expect(throws: MeshError.notRunning) { try aliceNode.send(Data([1]), to: nil, at: moment()) }
    }
}
