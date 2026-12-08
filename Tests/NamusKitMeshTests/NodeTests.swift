import Foundation
import NamusKitIdentity
@testable import NamusKitMesh
import Testing

/// Two nodes joined by hand, so a test can hold back, reorder, forge or replay single datagrams.
@Suite struct NodeTests {
    let alice = Identity()
    let bob = Identity()
    let aliceLink = Mesh.LinkID.random()
    let bobLink = Mesh.LinkID.random()

    func moment(_ elapsed: Duration = .zero) -> Moment {
        Moment(elapsed: elapsed, date: testStartDate.addingTimeInterval(elapsed / .seconds(1)))
    }

    func makeNode(_ identity: Identity, announcement: Data = Data(), policy: Mesh.Policy = .immediateRelays, seed: UInt64) -> Node {
        var node = Node(identity: identity, announcement: announcement, policy: policy, random: .seeded(seed), log: .disabled)
        node.start(at: moment())
        return node
    }

    func drain(_ node: inout Node, _ link: Mesh.LinkID) -> [Data] {
        var datagrams: [Data] = []
        while let datagram = node.nextDatagram(for: link) {
            datagrams.append(datagram)
        }
        return datagrams
    }

    /// Alice and Bob, linked, each knowing the other.
    func linkedPair(policy: Mesh.Policy = .immediateRelays) -> (Node, Node) {
        var a = makeNode(alice, announcement: Data("Alice".utf8), policy: policy, seed: 1)
        var b = makeNode(bob, policy: policy, seed: 2)
        a.openLink(aliceLink, maximumDatagramLength: 512, at: moment())
        b.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        for datagram in drain(&a, aliceLink) { b.receive(datagram, over: bobLink, at: moment()) }
        for datagram in drain(&b, bobLink) { a.receive(datagram, over: aliceLink, at: moment()) }
        return (a, b)
    }

    // MARK: Announces

    @Test func linkedNodesKnowEachOtherAsNeighbours() throws {
        var (a, b) = linkedPair()
        let peer = try #require(b.peers.first)
        #expect(b.peers.count == 1)
        #expect(peer.identity == alice.publicIdentity)
        #expect(peer.announcement == Data("Alice".utf8))
        #expect(peer.hopCount == 1)
        #expect(peer.isNeighbor)
        #expect(a.peers.map(\.identity) == [bob.publicIdentity])
        let outputs1 = a.takeOutputs()
        #expect(outputs1.peersChanged)
        let outputs2 = b.takeOutputs()
        #expect(outputs2.peersChanged)
    }

    @Test func anAnnounceWithABadSignatureIsDropped() {
        var a = makeNode(alice, seed: 1)
        var b = makeNode(bob, seed: 2)
        a.openLink(aliceLink, maximumDatagramLength: 512, at: moment())
        b.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        var datagram = drain(&a, aliceLink)[0]
        datagram[datagram.count - 1] ^= 1
        b.receive(datagram, over: bobLink, at: moment())
        #expect(b.peers.isEmpty)
    }

    @Test func anAnnounceClaimingAnotherPeersIDIsRefused() throws {
        var (a, b) = linkedPair()
        let mallory = Identity()
        let forged = try Packet.signed(
            kind: .announce,
            id: 999,
            timestamp: moment().timestamp + 1,
            sender: a.peerID,
            recipient: nil,
            hopLimit: 7,
            content: AnnounceContent(identity: mallory.publicIdentity, announcement: Data()).encoded(),
            key: mallory.signingKey
        )
        b.receive(Datagram.packet(forged.encoded()).encoded(), over: bobLink, at: moment())
        #expect(b.peers.map(\.identity) == [alice.publicIdentity])
        try a.send(Data("still me".utf8), to: nil, at: moment())
        for datagram in drain(&a, aliceLink) { b.receive(datagram, over: bobLink, at: moment()) }
        let outputs = b.takeOutputs()
        #expect(outputs.messages.map(\.sender) == [alice.publicIdentity])
    }

    @Test func aNodeIgnoresAnnouncesOfItsOwnIdentity() throws {
        var (_, b) = linkedPair()
        let echo = try Packet.signed(
            kind: .announce,
            id: 5,
            timestamp: moment().timestamp,
            sender: PeerID(rawValue: 77),
            recipient: nil,
            hopLimit: 7,
            content: AnnounceContent(identity: bob.publicIdentity, announcement: Data()).encoded(),
            key: bob.signingKey
        )
        b.receive(Datagram.packet(echo.encoded()).encoded(), over: bobLink, at: moment())
        #expect(b.peers.map(\.identity) == [alice.publicIdentity])
    }

    @Test func aNewAnnouncementReachesPeersAtOnce() throws {
        var (a, b) = linkedPair()
        _ = b.takeOutputs()
        try a.setAnnouncement(Data("Alice B.".utf8), at: moment(.seconds(1)))
        for datagram in drain(&a, aliceLink) { b.receive(datagram, over: bobLink, at: moment(.seconds(1))) }
        #expect(b.peers.first?.announcement == Data("Alice B.".utf8))
        let outputs = b.takeOutputs()
        #expect(outputs.peersChanged)
    }

    @Test func anAnnouncementLongerThanTheMaximumIsRefused() {
        var (a, _) = linkedPair()
        #expect(throws: MeshError.payloadTooLarge(length: 513, maximum: 512)) {
            try a.setAnnouncement(.pattern(count: 513), at: moment())
        }
    }

    // MARK: Messages

    @Test func aMessageThatOvertakesItsSendersAnnounceWaitsForIt() throws {
        var a = makeNode(alice, seed: 1)
        var b = makeNode(bob, seed: 2)
        a.openLink(aliceLink, maximumDatagramLength: 512, at: moment())
        b.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        let announce = drain(&a, aliceLink)
        try a.send(Data("hi".utf8), to: nil, at: moment())
        for datagram in drain(&a, aliceLink) { b.receive(datagram, over: bobLink, at: moment()) }
        let outputs1 = b.takeOutputs()
        #expect(outputs1.messages.isEmpty)
        #expect(b.heldMessageCount == 1)
        for datagram in announce { b.receive(datagram, over: bobLink, at: moment()) }
        let outputs2 = b.takeOutputs()
        #expect(outputs2.messages.map(\.payload) == [Data("hi".utf8)])
        #expect(b.heldMessageCount == 0)
    }

    @Test func aHeldMessageWhoseSenderNeverAnnouncesIsDropped() throws {
        var a = makeNode(alice, seed: 1)
        var b = makeNode(bob, seed: 2)
        a.openLink(aliceLink, maximumDatagramLength: 512, at: moment())
        b.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        let announce = drain(&a, aliceLink)
        try a.send(Data("hi".utf8), to: nil, at: moment())
        for datagram in drain(&a, aliceLink) { b.receive(datagram, over: bobLink, at: moment()) }
        #expect(b.heldMessageCount == 1)
        b.advance(to: moment(Mesh.Policy.standard.announceInterval))
        #expect(b.heldMessageCount == 0)
        for datagram in announce { b.receive(datagram, over: bobLink, at: moment(.seconds(16))) }
        let outputs = b.takeOutputs()
        #expect(outputs.messages.isEmpty)
    }

    @Test func aMessageSignedByAnotherKeyIsDroppedAndNotRelayed() throws {
        var (a, b) = linkedPair()
        let mallory = Identity()
        let forged = try Packet.signed(
            kind: .message,
            id: 1_234,
            timestamp: moment().timestamp,
            sender: a.peerID,
            recipient: nil,
            hopLimit: 7,
            content: MessageContent.encoded(Data("from Alice, honest".utf8)),
            key: mallory.signingKey
        )
        let carol = Mesh.LinkID.random()
        b.openLink(carol, maximumDatagramLength: 512, at: moment())
        _ = drain(&b, carol)
        b.receive(Datagram.packet(forged.encoded()).encoded(), over: bobLink, at: moment())
        let outputs = b.takeOutputs()
        #expect(outputs.messages.isEmpty)
        let datagrams = drain(&b, carol)
        #expect(datagrams.isEmpty)
    }

    @Test func aPacketFarFromTheClockIsDroppedAsStale() throws {
        var (a, b) = linkedPair()
        let lifetime = Mesh.Policy.standard.packetLifetime
        try a.send(Data("late".utf8), to: nil, at: moment())
        let late = drain(&a, aliceLink)
        try a.send(Data("in time".utf8), to: nil, at: moment())
        let inTime = drain(&a, aliceLink)
        for datagram in late { b.receive(datagram, over: bobLink, at: moment(lifetime + .seconds(1))) }
        for datagram in inTime { b.receive(datagram, over: bobLink, at: moment(lifetime)) }
        let outputs = b.takeOutputs()
        #expect(outputs.messages.map(\.payload) == [Data("in time".utf8)])
    }

    @Test func aCopyOfAPacketIsDeliveredOnce() throws {
        var (a, b) = linkedPair()
        try a.send(Data("once".utf8), to: nil, at: moment())
        let datagrams = drain(&a, aliceLink)
        for datagram in datagrams + datagrams { b.receive(datagram, over: bobLink, at: moment()) }
        let outputs = b.takeOutputs()
        #expect(outputs.messages.count == 1)
    }

    @Test func aMessageForAnotherDeviceIsNotDeliveredHere() throws {
        var (a, b) = linkedPair()
        let packet = try Packet.signed(
            kind: .message,
            id: 77,
            timestamp: moment().timestamp,
            sender: a.peerID,
            recipient: PeerID(rawValue: 0xC0FFEE),
            hopLimit: 7,
            content: MessageContent.encoded(Data("for Carol".utf8)),
            key: alice.signingKey
        )
        b.receive(Datagram.packet(packet.encoded()).encoded(), over: bobLink, at: moment())
        let outputs = b.takeOutputs()
        #expect(outputs.messages.isEmpty)
    }

    @Test func aMessageTooLargeForThePolicyIsRefused() {
        var (a, _) = linkedPair()
        let maximum = Mesh.Policy.standard.maximumMessageLength
        #expect(throws: MeshError.payloadTooLarge(length: maximum + 1, maximum: maximum)) {
            try a.send(.pattern(count: maximum + 1), to: nil, at: moment())
        }
    }

    @Test func sendingNeedsARunningNodeALinkAndAKnownRecipient() {
        var stopped = Node(identity: alice, announcement: Data(), policy: .standard, random: .seeded(1), log: .disabled)
        #expect(throws: MeshError.notRunning) { try stopped.send(Data([1]), to: nil, at: moment()) }
        var alone = makeNode(alice, seed: 1)
        #expect(throws: MeshError.notConnected) { try alone.send(Data([1]), to: nil, at: moment()) }
        var (a, _) = linkedPair()
        #expect(throws: MeshError.peerUnreachable) {
            try a.send(Data([1]), to: Identity().fingerprint, at: moment())
        }
    }

    @Test func aFullLinkRefusesMoreThanItHolds() throws {
        var policy = Mesh.Policy.immediateRelays
        policy.linkQueueCapacity = 600
        var (a, _) = linkedPair(policy: policy)
        try a.send(.pattern(count: 400), to: nil, at: moment())
        #expect(throws: MeshError.congested) { try a.send(.pattern(count: 400), to: nil, at: moment()) }
        _ = drain(&a, aliceLink)
        try a.send(.pattern(count: 400), to: nil, at: moment())
    }

    // MARK: Peer IDs

    @Test func aNodeTakesANewPeerIDEveryLifetimeAndPeersFollow() throws {
        var policy = Mesh.Policy.immediateRelays
        policy.peerIDLifetime = .seconds(600)
        var (a, b) = linkedPair(policy: policy)
        let firstID = a.peerID
        // Bob sends to Alice's first ID; Alice changes it before the message arrives.
        try b.send(Data("to the old ID".utf8), to: alice.fingerprint, at: moment(.seconds(599)))
        let inFlight = drain(&b, bobLink)
        a.advance(to: moment(.seconds(600)))
        #expect(a.peerID != firstID)
        for datagram in inFlight { a.receive(datagram, over: aliceLink, at: moment(.seconds(600))) }
        let outputs1 = a.takeOutputs()
        #expect(outputs1.messages.map(\.payload) == [Data("to the old ID".utf8)])
        // Alice's new announce went out at once; Bob follows it.
        for datagram in drain(&a, aliceLink) { b.receive(datagram, over: bobLink, at: moment(.seconds(600))) }
        #expect(b.peers.count == 1)
        try b.send(Data("to the new ID".utf8), to: alice.fingerprint, at: moment(.seconds(601)))
        for datagram in drain(&b, bobLink) { a.receive(datagram, over: aliceLink, at: moment(.seconds(601))) }
        let outputs2 = a.takeOutputs()
        #expect(outputs2.messages.map(\.payload) == [Data("to the new ID".utf8)])
    }

    @Test func anOlderAnnounceArrivingLateDoesNotMoveAPeerBack() throws {
        var policy = Mesh.Policy.immediateRelays
        policy.peerIDLifetime = .seconds(600)
        policy.packetLifetime = .seconds(3_600)
        var a = makeNode(alice, policy: policy, seed: 1)
        var b = makeNode(bob, policy: policy, seed: 2)
        let aliceSecondLink = Mesh.LinkID.random()
        let bobSecondLink = Mesh.LinkID.random()
        a.openLink(aliceLink, maximumDatagramLength: 512, at: moment())
        a.openLink(aliceSecondLink, maximumDatagramLength: 512, at: moment())
        b.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        for datagram in drain(&a, aliceLink) { b.receive(datagram, over: bobLink, at: moment()) }
        // The announce on the second link is held up, as on a slow path, until after Alice changes her ID.
        let delayed = drain(&a, aliceSecondLink)
        a.advance(to: moment(.seconds(600)))
        for datagram in drain(&a, aliceLink) { b.receive(datagram, over: bobLink, at: moment(.seconds(600))) }
        b.openLink(bobSecondLink, maximumDatagramLength: 512, at: moment(.seconds(601)))
        for datagram in delayed { b.receive(datagram, over: bobSecondLink, at: moment(.seconds(601))) }
        // Past the time Alice still takes packets for her first ID, Bob's message reaches her only at the new one.
        try b.send(Data("to the new ID".utf8), to: alice.fingerprint, at: moment(.seconds(700)))
        for datagram in drain(&b, bobLink) { a.receive(datagram, over: aliceLink, at: moment(.seconds(700))) }
        let outputs = a.takeOutputs()
        #expect(outputs.messages.map(\.payload) == [Data("to the new ID".utf8)])
    }

    // MARK: Links

    @Test func aPeerWhoseOnlyLinkClosesLeavesAtOnce() {
        var (a, b) = linkedPair()
        _ = b.takeOutputs()
        b.closeLink(bobLink, at: moment(.seconds(1)))
        #expect(b.peers.isEmpty)
        let outputs = b.takeOutputs()
        #expect(outputs.peersChanged)
        a.closeAllLinks(at: moment(.seconds(1)))
        #expect(a.peers.isEmpty)
    }

    @Test func aLinkTooShortForFragmentsIsIgnored() {
        var a = makeNode(alice, seed: 1)
        let tiny = Mesh.LinkID.random()
        a.openLink(tiny, maximumDatagramLength: Datagram.fragmentHeaderLength, at: moment())
        #expect(a.nextDatagram(for: tiny) == nil)
        #expect(throws: MeshError.notConnected) { try a.send(Data([1]), to: nil, at: moment()) }
    }

    @Test func stoppingForgetsEverything() throws {
        var (a, _) = linkedPair()
        _ = a.takeOutputs()
        a.stop()
        #expect(!a.isRunning)
        #expect(a.peers.isEmpty)
        #expect(a.nextDeadline == nil)
        let outputs = a.takeOutputs()
        #expect(outputs.peersChanged)
        #expect(throws: MeshError.notRunning) { try a.send(Data([1]), to: nil, at: moment()) }
    }
}
