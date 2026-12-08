import Foundation
import NamusKitIdentity
@testable import NamusKitMesh
import Testing

/// How a node takes announces: who it believes, and what it refuses.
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
        let outputs1 = aliceNode.takeOutputs()
        #expect(outputs1.peersChanged)
        let outputs2 = bobNode.takeOutputs()
        #expect(outputs2.peersChanged)
    }

    @Test func anAnnounceWithABadSignatureIsDropped() {
        var aliceNode = makeNode(alice, seed: 1)
        var bobNode = makeNode(bob, seed: 2)
        aliceNode.openLink(aliceLink, maximumDatagramLength: 512, at: moment())
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        var datagram = drain(&aliceNode, aliceLink)[0]
        datagram[datagram.count - 1] ^= 1
        bobNode.receive(datagram, over: bobLink, at: moment())
        #expect(bobNode.peers.isEmpty)
    }

    @Test func anAnnounceClaimingAnotherPeersIDIsRefused() throws {
        var (aliceNode, bobNode) = linkedPair()
        let mallory = Identity()
        var forged = Packet(
            kind: .announce,
            id: 999,
            timestamp: moment().timestamp + 1,
            sender: aliceNode.peerID,
            recipient: nil,
            hopLimit: 7
        )
        let content = AnnounceContent(identity: mallory.publicIdentity, announcement: Data())
        try forged.sign(content.encoded(), with: mallory.signingKey)
        bobNode.receive(Datagram.packet(forged.encoded()).encoded(), over: bobLink, at: moment())
        #expect(bobNode.peers.map(\.identity) == [alice.publicIdentity])
        try aliceNode.send(Data("still me".utf8), to: nil, at: moment())
        deliver(drain(&aliceNode, aliceLink), to: &bobNode, over: bobLink, at: moment())
        let outputs = bobNode.takeOutputs()
        #expect(outputs.messages.map(\.sender) == [alice.publicIdentity])
    }

    @Test func aNodeIgnoresAnnouncesOfItsOwnIdentity() throws {
        var (_, bobNode) = linkedPair()
        var echo = Packet(
            kind: .announce,
            id: 5,
            timestamp: moment().timestamp,
            sender: PeerID(rawValue: 77),
            recipient: nil,
            hopLimit: 7
        )
        let content = AnnounceContent(identity: bob.publicIdentity, announcement: Data())
        try echo.sign(content.encoded(), with: bob.signingKey)
        bobNode.receive(Datagram.packet(echo.encoded()).encoded(), over: bobLink, at: moment())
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
}

/// How a node delivers messages: signatures, order, freshness, copies and limits.
@Suite struct NodeMessageTests: TwoNodeTesting {
    let alice = Identity()
    let bob = Identity()
    let aliceLink = Mesh.LinkID.random()
    let bobLink = Mesh.LinkID.random()

    @Test func aMessageThatOvertakesItsSendersAnnounceWaitsForIt() throws {
        var aliceNode = makeNode(alice, seed: 1)
        var bobNode = makeNode(bob, seed: 2)
        aliceNode.openLink(aliceLink, maximumDatagramLength: 512, at: moment())
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        let announce = drain(&aliceNode, aliceLink)
        try aliceNode.send(Data("hi".utf8), to: nil, at: moment())
        deliver(drain(&aliceNode, aliceLink), to: &bobNode, over: bobLink, at: moment())
        let outputs1 = bobNode.takeOutputs()
        #expect(outputs1.messages.isEmpty)
        #expect(bobNode.heldMessageCount == 1)
        deliver(announce, to: &bobNode, over: bobLink, at: moment())
        let outputs2 = bobNode.takeOutputs()
        #expect(outputs2.messages.map(\.payload) == [Data("hi".utf8)])
        #expect(bobNode.heldMessageCount == 0)
    }

    @Test func aHeldMessageWhoseSenderNeverAnnouncesIsDropped() throws {
        var aliceNode = makeNode(alice, seed: 1)
        var bobNode = makeNode(bob, seed: 2)
        aliceNode.openLink(aliceLink, maximumDatagramLength: 512, at: moment())
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        let announce = drain(&aliceNode, aliceLink)
        try aliceNode.send(Data("hi".utf8), to: nil, at: moment())
        deliver(drain(&aliceNode, aliceLink), to: &bobNode, over: bobLink, at: moment())
        #expect(bobNode.heldMessageCount == 1)
        bobNode.advance(to: moment(Mesh.Policy.standard.announceInterval))
        #expect(bobNode.heldMessageCount == 0)
        deliver(announce, to: &bobNode, over: bobLink, at: moment(.seconds(16)))
        let outputs = bobNode.takeOutputs()
        #expect(outputs.messages.isEmpty)
    }

    @Test func aMessageSignedByAnotherKeyIsDroppedAndNotRelayed() throws {
        var (aliceNode, bobNode) = linkedPair()
        let mallory = Identity()
        var forged = Packet(
            kind: .message,
            id: 1_234,
            timestamp: moment().timestamp,
            sender: aliceNode.peerID,
            recipient: nil,
            hopLimit: 7
        )
        try forged.sign(MessageContent.encoded(Data("from Alice, honest".utf8)), with: mallory.signingKey)
        let carol = Mesh.LinkID.random()
        bobNode.openLink(carol, maximumDatagramLength: 512, at: moment())
        _ = drain(&bobNode, carol)
        bobNode.receive(Datagram.packet(forged.encoded()).encoded(), over: bobLink, at: moment())
        let outputs = bobNode.takeOutputs()
        #expect(outputs.messages.isEmpty)
        let datagrams = drain(&bobNode, carol)
        #expect(datagrams.isEmpty)
    }

    @Test func aPacketFarFromTheClockIsDroppedAsStale() throws {
        var (aliceNode, bobNode) = linkedPair()
        let lifetime = Mesh.Policy.standard.packetLifetime
        try aliceNode.send(Data("late".utf8), to: nil, at: moment())
        let late = drain(&aliceNode, aliceLink)
        try aliceNode.send(Data("in time".utf8), to: nil, at: moment())
        let inTime = drain(&aliceNode, aliceLink)
        deliver(late, to: &bobNode, over: bobLink, at: moment(lifetime + .seconds(1)))
        deliver(inTime, to: &bobNode, over: bobLink, at: moment(lifetime))
        let outputs = bobNode.takeOutputs()
        #expect(outputs.messages.map(\.payload) == [Data("in time".utf8)])
    }

    @Test func aCopyOfAPacketIsDeliveredOnce() throws {
        var (aliceNode, bobNode) = linkedPair()
        try aliceNode.send(Data("once".utf8), to: nil, at: moment())
        let datagrams = drain(&aliceNode, aliceLink)
        for datagram in datagrams + datagrams { bobNode.receive(datagram, over: bobLink, at: moment()) }
        let outputs = bobNode.takeOutputs()
        #expect(outputs.messages.count == 1)
    }

    @Test func aMessageForAnotherDeviceIsNotDeliveredHere() throws {
        var (aliceNode, bobNode) = linkedPair()
        var packet = Packet(
            kind: .message,
            id: 77,
            timestamp: moment().timestamp,
            sender: aliceNode.peerID,
            recipient: PeerID(rawValue: 0xC0FFEE),
            hopLimit: 7
        )
        try packet.sign(MessageContent.encoded(Data("for Carol".utf8)), with: alice.signingKey)
        bobNode.receive(Datagram.packet(packet.encoded()).encoded(), over: bobLink, at: moment())
        let outputs = bobNode.takeOutputs()
        #expect(outputs.messages.isEmpty)
    }

    @Test func aMessageTooLargeForThePolicyIsRefused() {
        var (aliceNode, _) = linkedPair()
        let maximum = Mesh.Policy.standard.maximumMessageLength
        #expect(throws: MeshError.payloadTooLarge(length: maximum + 1, maximum: maximum)) {
            try aliceNode.send(.pattern(count: maximum + 1), to: nil, at: moment())
        }
    }

    @Test func sendingNeedsARunningNodeALinkAndAKnownRecipient() {
        var stopped = Node(identity: alice, announcement: Data(), policy: .standard, random: .seeded(1), log: .disabled)
        #expect(throws: MeshError.notRunning) { try stopped.send(Data([1]), to: nil, at: moment()) }
        var alone = makeNode(alice, seed: 1)
        #expect(throws: MeshError.notConnected) { try alone.send(Data([1]), to: nil, at: moment()) }
        var (aliceNode, _) = linkedPair()
        #expect(throws: MeshError.peerUnreachable) {
            try aliceNode.send(Data([1]), to: Identity().fingerprint, at: moment())
        }
    }

    @Test func aFullLinkRefusesMoreThanItHolds() throws {
        var policy = Mesh.Policy.immediateRelays
        policy.linkQueueCapacity = 600
        var (aliceNode, _) = linkedPair(policy: policy)
        try aliceNode.send(.pattern(count: 400), to: nil, at: moment())
        #expect(throws: MeshError.congested) { try aliceNode.send(.pattern(count: 400), to: nil, at: moment()) }
        _ = drain(&aliceNode, aliceLink)
        try aliceNode.send(.pattern(count: 400), to: nil, at: moment())
    }
}

/// How a node changes its peer ID, and how peers follow.
@Suite struct NodePeerIDTests: TwoNodeTesting {
    let alice = Identity()
    let bob = Identity()
    let aliceLink = Mesh.LinkID.random()
    let bobLink = Mesh.LinkID.random()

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
}

/// What a node does as links open, close and stop.
@Suite struct NodeLinkTests: TwoNodeTesting {
    let alice = Identity()
    let bob = Identity()
    let aliceLink = Mesh.LinkID.random()
    let bobLink = Mesh.LinkID.random()

    @Test func aPeerWhoseOnlyLinkClosesLeavesAtOnce() {
        var (aliceNode, bobNode) = linkedPair()
        _ = bobNode.takeOutputs()
        bobNode.closeLink(bobLink, at: moment(.seconds(1)))
        #expect(bobNode.peers.isEmpty)
        let outputs = bobNode.takeOutputs()
        #expect(outputs.peersChanged)
        aliceNode.closeAllLinks(at: moment(.seconds(1)))
        #expect(aliceNode.peers.isEmpty)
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
