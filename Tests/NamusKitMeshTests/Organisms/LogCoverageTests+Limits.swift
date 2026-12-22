import Foundation
import NamusKitCore
import NamusKitIdentity
@testable import NamusKitMesh
import Testing

/// What a node logs at its limits, and when it chooses not to pass a packet on: full links, relays it drops, calls off
/// or leaves to others, messages it holds too many of, announces it drops, and links that don't prove where they lead
/// or lead back to the device itself.
extension LogCoverageTests {
    // MARK: Full links

    @Test func aFullLinkLogsTheRelaysItDropsAndTheFramesItTurnsAway() throws {
        var policy = Mesh.Policy.immediateRelays
        policy.linkQueueCapacity = 600
        var bobNode = makeNode(bob, policy: policy, seed: 2, log: log)
        let outLink = Mesh.LinkID.random()
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        bobNode.openLink(outLink, maximumDatagramLength: 512, at: moment())
        _ = drain(&bobNode, bobLink)
        var carol = ScriptedSender()
        bobNode.receive(try carol.announce(timestamp: moment().timestamp), over: bobLink, at: moment())
        _ = drain(&bobNode, outLink)
        // Each relay of a 300-byte broadcast takes about 400 bytes: the second doesn't fit beside the first.
        for _ in 0 ..< 2 {
            let broadcast = try carol.broadcast(.pattern(count: 300), timestamp: moment().timestamp)
            bobNode.receive(broadcast, over: bobLink, at: moment())
        }
        try bobNode.send(.pattern(count: 300), to: nil, at: moment())
        #expect(throws: MeshError.congested) { try bobNode.send(.pattern(count: 300), to: nil, at: moment()) }

        expectEntry(.warning, "Dropped a relay on 1 full link(s)")
        expectEntry(.warning, "Dropped 1 relay(s) waiting on \(token(outLink)), to make room for a more urgent frame")
        expectEntry(.warning, "The queue on \(token(outLink)) has no room: turned away a frame of this device's own")
        expectEntry(.warning, "The queue on \(token(bobLink)) has no room: turned away a frame of this device's own")
        expectEntry(.error, "Couldn't send a broadcast: MeshError.congested")
        expectNothingPersonal(revealing: [bobNode])
    }

    @Test func aMessageOverThePolicysLengthIsARejectedInput() {
        var (aliceNode, _) = linkedPair(log: log)
        let maximum = Mesh.Policy.standard.maximumMessageLength
        #expect(throws: MeshError.payloadTooLarge(length: maximum + 1, maximum: maximum)) {
            try aliceNode.send(.pattern(count: maximum + 1), to: nil, at: moment())
        }

        expectEntry(.warning, "Refused a broadcast of \(maximum + 1) bytes, over the \(maximum) allowed")
        expectNothingPersonal(revealing: [aliceNode])
    }

    // MARK: Relays

    @Test func relaysPastTheMostThatWaitAreDropped() throws {
        var bobNode = makeNode(bob, policy: .standard, seed: 2, log: log)
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        var carol = ScriptedSender()
        bobNode.receive(try carol.announce(timestamp: moment().timestamp), over: bobLink, at: moment())
        // The announce waits to be relayed too: one more broadcast than leaves room fills the relays up.
        for _ in 0 ..< Node.maximumScheduledRelays {
            bobNode.receive(try carol.broadcast(Data([1]), timestamp: moment().timestamp), over: bobLink, at: moment())
        }

        #expect(bobNode.scheduledRelayCount == Node.maximumScheduledRelays)
        expectEntry(.warning, "Dropped a relay: \(Node.maximumScheduledRelays) wait already")
        #expect(entries(saying: "Dropped a relay:").count == 1)
        expectNothingPersonal(revealing: [bobNode])
    }

    @Test func aRelayLeftToOtherNeighboursByChanceIsLogged() throws {
        var bobNode = makeNode(bob, seed: 2, log: log)
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        for _ in 0 ..< 4 {
            bobNode.openLink(.random(), maximumDatagramLength: 512, at: moment())
        }
        var carol = ScriptedSender()
        bobNode.receive(try carol.announce(timestamp: moment().timestamp), over: bobLink, at: moment())
        // Five neighbours relay a broadcast with a chance of one in two: one of twenty is left to the others.
        for _ in 0 ..< 20 {
            bobNode.receive(try carol.broadcast(Data([1]), timestamp: moment().timestamp), over: bobLink, at: moment())
        }

        expectEntry(.debug, "Left a relay to the other 5 neighbours, by chance")
        expectNothingPersonal(revealing: [bobNode])
    }

    @Test func aRelayEveryNeighbourHasAlreadyIsCalledOff() throws {
        var (aliceNode, bobNode) = linkedPair(policy: .standard, log: log)
        let carol = Mesh.LinkID.random()
        bobNode.openLink(carol, maximumDatagramLength: 512, at: moment())
        _ = drain(&bobNode, carol)
        try aliceNode.send(Self.personal, to: nil, at: moment())
        let broadcast = drain(&aliceNode, aliceLink)
        deliver(broadcast, to: &bobNode, over: bobLink, at: moment())
        // Carol's end relays the broadcast too, before Bob's relay is due: Bob's neighbours all have it.
        deliver(broadcast, to: &bobNode, over: carol, at: moment())

        expectEntry(.debug, "Relaying a packet in")
        expectEntry(.debug, "Called off a relay: every neighbour has the packet")
        #expect(entries(saying: "Relayed a packet").isEmpty)
        expectNothingPersonal(revealing: [aliceNode, bobNode])
    }

    // MARK: Held messages

    @Test func theOldestHeldMessageIsDroppedPastTheMostThatAreHeld() throws {
        var bobNode = makeNode(bob, seed: 2, log: log)
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        var carol = ScriptedSender()
        for _ in 0 ... Node.maximumHeldMessages {
            bobNode.receive(try carol.broadcast(Data([1]), timestamp: moment().timestamp), over: bobLink, at: moment())
        }

        #expect(bobNode.heldMessageCount == Node.maximumHeldMessages)
        expectEntry(
            .warning,
            "Dropped the oldest held message from \(token(bobLink)), which held the most: more than "
                + "\(Node.maximumHeldMessages) were held"
        )
        expectNothingPersonal(revealing: [bobNode])
    }

    @Test func aHeldMessageWhoseSignatureDoesntMatchItsAnnounceIsARejectedInput() throws {
        var aliceNode = makeNode(alice, seed: 1, log: log)
        aliceNode.openLink(aliceLink, maximumDatagramLength: 512, at: moment())
        let announce = drain(&aliceNode, aliceLink)
        var forged = Packet(
            kind: .message,
            id: 4_321,
            timestamp: moment().timestamp,
            sender: aliceNode.peerID,
            recipient: nil,
            hopLimit: 7
        )
        try forged.sign(MessageContent.encoded(Self.personal), with: Identity().signingKey)
        var bobNode = makeNode(bob, seed: 2, log: log)
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        bobNode.receive(Datagram.packet(forged.encoded()).encoded(), over: bobLink, at: moment())
        deliver(announce, to: &bobNode, over: bobLink, at: moment())

        expectEntry(.warning, "Dropped a held message whose signature doesn't match \(token(alice))")
        expectNothingPersonal(revealing: [aliceNode, bobNode])
    }

    // MARK: Announces

    @Test func anOlderAnnounceAndAPeerPastItsNeighboursShareAreLeftOut() throws {
        var policy = Mesh.Policy.immediateRelays
        policy.maximumPeers = 2
        var bobNode = makeNode(bob, policy: policy, seed: 2, log: log)
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        let later = moment(.seconds(5))
        var carol = ScriptedSender()
        bobNode.receive(try carol.announce(timestamp: later.timestamp), over: bobLink, at: later)
        bobNode.receive(try carol.announce(timestamp: moment().timestamp), over: bobLink, at: later)
        for nonceByte in UInt8(1) ... 3 {
            var other = ScriptedSender(nonceByte: nonceByte)
            bobNode.receive(try other.announce(timestamp: later.timestamp), over: bobLink, at: later)
        }

        expectEntry(.debug, "Dropped an announce from \(redactor.redact(carol.identity.fingerprint.rawRepresentation))")
        expectEntry(.debug, "older than the last one taken")
        expectEntry(.notice, "Left out a peer: its neighbour holds its share of the peers known")
        expectNothingPersonal(revealing: [bobNode])
    }

    // MARK: Where links lead

    @Test func aProofOnALinkThatHasntProvedWhereItLeadsIsChecked() throws {
        var (_, bobNode) = linkedPair(log: log)
        let fresh = Mesh.LinkID.random()
        bobNode.openLink(fresh, maximumDatagramLength: 512, at: moment())
        let elsewhere = LinkChallenge(nonce: Data(repeating: 1, count: LinkChallenge.nonceLength))
        let proof = try LinkProof(answering: elsewhere, as: alice).encoded()
        bobNode.receive(Datagram.packet(Data([LinkProof.kind])).encoded(), over: fresh, at: moment())
        bobNode.receive(Datagram.packet(proof).encoded(), over: fresh, at: moment())
        let closed = Mesh.LinkID.random()
        bobNode.receiveFrame(elsewhere.encoded(), over: closed, at: moment())
        bobNode.receiveFrame(proof, over: closed, at: moment())

        expectEntry(.warning, "Dropped a link proof that doesn't parse, from \(token(fresh))")
        expectEntry(.debug, "Dropped a link proof on \(token(fresh)) that doesn't answer its challenge")
        expectEntry(.debug, "Ignored a challenge on \(token(closed)), which isn't open")
        expectEntry(.debug, "Ignored a link proof on \(token(closed)), which isn't open")
        expectNothingPersonal(revealing: [bobNode])
    }

    @Test func aLinkThatLeadsBackToThisDeviceIsLoggedAndSoIsItsOwnAnnounce() throws {
        var aliceNode = makeNode(alice, seed: 1, log: log)
        let loop = Mesh.LinkID.random()
        aliceNode.openLink(loop, maximumDatagramLength: 512, at: moment())
        deliver(drain(&aliceNode, loop), to: &aliceNode, over: loop, at: moment())
        deliver(drain(&aliceNode, loop), to: &aliceNode, over: loop, at: moment())
        var earlierSelf = ScriptedSender(identity: alice, nonceByte: 9)
        aliceNode.receive(try earlierSelf.announce(timestamp: moment().timestamp), over: loop, at: moment())

        expectEntry(.debug, "Dropped a copy of this device's own packet")
        expectEntry(.debug, "\(token(loop)) leads back to this device")
        expectEntry(.debug, "Dropped this device's own announce, under an earlier peer ID")
        expectNothingPersonal(revealing: [aliceNode])
    }
}
