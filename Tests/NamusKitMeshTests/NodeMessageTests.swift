import Foundation
import NamusKitIdentity
@testable import NamusKitMesh
import Testing

/// How a node delivers and relays messages: signatures, order, freshness, copies and limits.
@Suite struct NodeMessageTests: TwoNodeTesting {
    let alice = Identity()
    let bob = Identity()
    let aliceLink = Mesh.LinkID.random()
    let bobLink = Mesh.LinkID.random()

    /// What Alice sends on a new link, split so a test can hand Bob her message before her announce.
    struct MessageAheadOfAnnounce {
        /// Her challenge and announce.
        var announce: [Data]
        /// A broadcast she sent after them.
        var message: [Data]
        /// The peer ID she sent both under.
        var peerID: PeerID
    }

    func messageAheadOfItsAnnounce(_ payload: Data = Data("hi".utf8)) throws -> MessageAheadOfAnnounce {
        var aliceNode = makeNode(alice, seed: 1)
        aliceNode.openLink(aliceLink, maximumDatagramLength: 512, at: moment())
        let announce = drain(&aliceNode, aliceLink)
        try aliceNode.send(payload, to: nil, at: moment())
        return MessageAheadOfAnnounce(
            announce: announce,
            message: drain(&aliceNode, aliceLink),
            peerID: aliceNode.peerID
        )
    }

    /// The kinds of the packets in `datagrams`, skipping link challenges and proofs.
    func packetKinds(_ datagrams: [Data]) -> [Packet.Kind] {
        datagrams.compactMap { datagram in
            guard case .packet(let bytes) = Datagram(decoding: datagram) else { return nil }
            return Packet(decoding: bytes)?.kind
        }
    }

    @Test func aMessageThatOvertakesItsSendersAnnounceWaitsForIt() throws {
        var bobNode = makeNode(bob, seed: 2)
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        let held = try messageAheadOfItsAnnounce()
        deliver(held.message, to: &bobNode, over: bobLink, at: moment())
        let outputs1 = bobNode.takeOutputs()
        #expect(outputs1.messages.isEmpty)
        #expect(bobNode.heldMessageCount == 1)
        deliver(held.announce, to: &bobNode, over: bobLink, at: moment())
        let outputs2 = bobNode.takeOutputs()
        #expect(outputs2.messages.map(\.payload) == [Data("hi".utf8)])
        #expect(bobNode.heldMessageCount == 0)
    }

    @Test func aHeldMessageOutlastsTheLatestAnnounceOfAJitteredInterval() throws {
        var bobNode = makeNode(bob, seed: 2)
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        let held = try messageAheadOfItsAnnounce()
        deliver(held.message, to: &bobNode, over: bobLink, at: moment())
        // The next announce can come a tenth of an interval late, and relays along the way add to that.
        let late = Mesh.Policy.standard.announceInterval * 1.1 + .seconds(2)
        bobNode.advance(to: moment(late))
        #expect(bobNode.heldMessageCount == 1)
        deliver(held.announce, to: &bobNode, over: bobLink, at: moment(late))
        let outputs = bobNode.takeOutputs()
        #expect(outputs.messages.map(\.payload) == [Data("hi".utf8)])
    }

    @Test func aHeldMessageWhoseSenderNeverAnnouncesIsDropped() throws {
        var bobNode = makeNode(bob, seed: 2)
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        let held = try messageAheadOfItsAnnounce()
        deliver(held.message, to: &bobNode, over: bobLink, at: moment())
        #expect(bobNode.heldMessageCount == 1)
        let timeout = Mesh.Policy.standard.peerTimeout
        bobNode.advance(to: moment(timeout))
        #expect(bobNode.heldMessageCount == 0)
        deliver(held.announce, to: &bobNode, over: bobLink, at: moment(timeout + .seconds(1)))
        let outputs = bobNode.takeOutputs()
        #expect(outputs.messages.isEmpty)
    }

    @Test func aMessageFromAnUnknownSenderIsRelayedOnlyOnceItsAnnounceArrives() throws {
        var bobNode = makeNode(bob, seed: 2)
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        let carolLink = Mesh.LinkID.random()
        bobNode.openLink(carolLink, maximumDatagramLength: 512, at: moment())
        _ = drain(&bobNode, carolLink)
        let held = try messageAheadOfItsAnnounce()
        deliver(held.message, to: &bobNode, over: bobLink, at: moment())
        let before = drain(&bobNode, carolLink)
        #expect(packetKinds(before).isEmpty, "nobody can check it yet")
        deliver(held.announce, to: &bobNode, over: bobLink, at: moment())
        let after = drain(&bobNode, carolLink)
        #expect(packetKinds(after).sorted { $0.rawValue < $1.rawValue } == [.announce, .message])
    }

    @Test func aHeldMessageWhoseSignatureFailsIsNeverRelayed() throws {
        var bobNode = makeNode(bob, seed: 2)
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        let carolLink = Mesh.LinkID.random()
        bobNode.openLink(carolLink, maximumDatagramLength: 512, at: moment())
        _ = drain(&bobNode, carolLink)
        let held = try messageAheadOfItsAnnounce()
        var forged = Packet(
            kind: .message,
            id: 4_321,
            timestamp: moment().timestamp,
            sender: held.peerID,
            recipient: nil,
            hopLimit: 7
        )
        try forged.sign(MessageContent.encoded(Data("from Alice, honest".utf8)), with: Identity().signingKey)
        bobNode.receive(Datagram.packet(forged.encoded()).encoded(), over: bobLink, at: moment())
        deliver(held.announce, to: &bobNode, over: bobLink, at: moment())
        let outputs = bobNode.takeOutputs()
        #expect(outputs.messages.isEmpty)
        let relayed = drain(&bobNode, carolLink)
        #expect(packetKinds(relayed) == [.announce])
        #expect(bobNode.heldMessageCount == 0)
    }

    @Test func aForgedCopyCarryingARealPacketsIDDoesNotStopTheRealOne() throws {
        var (aliceNode, bobNode) = linkedPair()
        try aliceNode.send(Data("real".utf8), to: nil, at: moment())
        let real = drain(&aliceNode, aliceLink)
        let realPacket = try #require(real.compactMap { datagram -> Packet? in
            guard case .packet(let bytes) = Datagram(decoding: datagram) else { return nil }
            return Packet(decoding: bytes)
        }.first)
        // A neighbour of Alice learns the ID from the header and races a forged copy ahead of the real one.
        var forged = realPacket
        try forged.sign(MessageContent.encoded(Data("fake".utf8)), with: Identity().signingKey)
        bobNode.receive(Datagram.packet(forged.encoded()).encoded(), over: bobLink, at: moment())
        // And one that claims to come from Bob himself.
        var mirrored = realPacket
        mirrored.sender = bobNode.peerID
        bobNode.receive(Datagram.packet(mirrored.encoded()).encoded(), over: bobLink, at: moment())
        deliver(real, to: &bobNode, over: bobLink, at: moment())
        let outputs = bobNode.takeOutputs()
        #expect(outputs.messages.map(\.payload) == [Data("real".utf8)])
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
        var stopped = makeNode(alice, seed: 1)
        stopped.stop()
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
