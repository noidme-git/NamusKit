import Foundation
import NamusKitCore
import NamusKitIdentity
@testable import NamusKitMesh
import NamusKitTesting
import Testing

/// Every operation of the mesh that sends, takes a packet in, changes a link or a peer, makes a decision or fails
/// writes to the log it's given: at the level docs/KITS.md sets, under "mesh", with links, peers and peer IDs redacted
/// and never a payload or an announcement.
///
/// The tests drive the mesh and the node inside it, whose datagrams they hand over one at a time, so they sit with the
/// organisms. Payloads and announcements name "alice"; no message may show them.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests: TwoNodeTesting {
    let alice = Identity()
    let bob = Identity()
    let aliceLink = Mesh.LinkID.random()
    let bobLink = Mesh.LinkID.random()
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))

    /// The log a mesh is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    /// The log a node is given by its mesh, under the mesh's category.
    var nodeLog: Log {
        var log = log
        log.category = "mesh"
        return log
    }

    static let personal = Data("alice's words".utf8)

    func token(_ identity: Identity) -> String { redactor.redact(identity.fingerprint.rawRepresentation) }
    func token(_ link: Mesh.LinkID) -> String { redactor.redact(link) }
    func token(_ peerID: PeerID) -> String { redactor.redact(peerID.rawValue) }

    // MARK: Links and peers

    @Test func linkingLogsTheChallengeTheProofAndThePeer() throws {
        var (aliceNode, bobNode) = linkedPair(log: nodeLog)
        bobNode.openLink(bobLink, maximumDatagramLength: 256, at: moment())
        bobNode.openLink(.random(), maximumDatagramLength: 3, at: moment())
        let second = Mesh.LinkID.random()
        let secondEnd = Mesh.LinkID.random()
        aliceNode.openLink(secondEnd, maximumDatagramLength: 512, at: moment())
        bobNode.openLink(second, maximumDatagramLength: 512, at: moment())
        let sent = drain(&aliceNode, secondEnd)
        bobNode.receive(sent[0], over: second, at: moment())
        deliver(sent, to: &bobNode, over: second, at: moment())

        expectEntry(.debug, "Took the peer ID \(token(aliceNode.peerID))")
        expectEntry(.debug, "Opened \(token(aliceLink)), with datagrams of 512 bytes: challenging the device at its")
        expectEntry(.debug, "Announced on 1 of 1 link(s)")
        expectEntry(.debug, "Answered the challenge on \(token(bobLink))")
        expectEntry(.debug, "\(token(bobLink)) proved it leads to \(token(alice))")
        expectEntry(.debug, "Found \(token(alice)), 1 hop(s) away")
        expectEntry(.debug, "The datagrams on \(token(bobLink)) now hold 256 bytes")
        expectEntry(.warning, "Ignored a link whose datagrams hold 3 bytes")
        expectEntry(.debug, "Ignored a challenge on \(token(second)): it's answered already, or doesn't parse")
        expectEntry(.debug, "\(token(alice)) announced itself again")
        expectNothingPersonal()
    }

    @Test func inputThatDoesntCheckIsAWarning() throws {
        var (aliceNode, bobNode) = linkedPair(log: nodeLog)
        bobNode.receive(Data(), over: bobLink, at: moment())
        bobNode.receive(Datagram.packet(Data([0x99])).encoded(), over: bobLink, at: moment())
        bobNode.receive(Datagram.packet(Data([LinkProof.kind])).encoded(), over: bobLink, at: moment())
        var forged = Packet(
            kind: .message,
            id: 1_234,
            timestamp: moment().timestamp,
            sender: aliceNode.peerID,
            recipient: nil,
            hopLimit: 7
        )
        try forged.sign(MessageContent.encoded(Self.personal), with: Identity().signingKey)
        bobNode.receive(Datagram.packet(forged.encoded()).encoded(), over: bobLink, at: moment())
        let claimed = PeerID(rawValue: 42)
        let impostor = try forgedAnnounce(by: Identity(), claiming: claimed, at: moment())
        bobNode.receive(impostor, over: bobLink, at: moment())
        _ = drain(&aliceNode, aliceLink)

        expectEntry(.warning, "Dropped a datagram that doesn't parse, from \(token(bobLink))")
        expectEntry(.warning, "Dropped a packet that doesn't parse, from \(token(bobLink))")
        expectEntry(.warning, "Dropped a link proof on \(token(bobLink)) that doesn't answer its challenge")
        expectEntry(.warning, "Dropped a message whose signature doesn't match \(token(alice))")
        expectEntry(.warning, "Dropped an announce that doesn't check, from \(token(bobLink))")
        expectNothingPersonal()
    }

    @Test func closingLinksAndForgettingPeersAreLogged() {
        var (_, bobNode) = linkedPair(log: nodeLog)
        bobNode.closeLink(bobLink, at: moment())
        bobNode.advance(to: moment(Mesh.Policy.standard.peerTimeout))
        var (_, otherBob) = linkedPair(log: nodeLog)
        otherBob.closeAllLinks(at: moment())

        expectEntry(.debug, "Closed \(token(bobLink))")
        expectEntry(.debug, "\(token(alice)) is no longer a neighbour")
        expectEntry(.debug, "Forgot \(token(alice)): not heard from for long")
        expectEntry(.debug, "Closed 1 link(s) and forgot 1 peer(s): nothing is in reach")
        expectNothingPersonal()
    }

    @Test func aNodeLogsItsAnnouncementAndItsNewPeerIDs() throws {
        var (aliceNode, _) = linkedPair(log: nodeLog)
        #expect(throws: MeshError.self) {
            try aliceNode.setAnnouncement(Data(count: Mesh.maximumAnnouncementLength + 1), at: moment())
        }
        try aliceNode.setAnnouncement(Data("alice again".utf8), at: moment())
        let lifetime = try #require(Mesh.Policy.standard.peerIDLifetime)
        aliceNode.advance(to: moment(lifetime))

        expectEntry(.warning, "Refused an announcement of 513 bytes, over the 512 allowed")
        expectEntry(.notice, "Changed the announcement: announcing it now")
        expectEntry(.info, "Changed the peer ID, as the policy asks, and announcing the new one")
        expectEntry(.debug, "Took the peer ID \(token(aliceNode.peerID))")
        expectNothingPersonal()
    }

    // MARK: Messages

    @Test func messagesLogWhatIsQueuedReceivedRelayedAndRefused() throws {
        var (aliceNode, bobNode) = linkedPair(log: nodeLog)
        try aliceNode.send(Self.personal, to: bob.fingerprint, at: moment())
        deliver(drain(&aliceNode, aliceLink), to: &bobNode, over: bobLink, at: moment())
        try aliceNode.send(Self.personal, to: nil, at: moment())
        let broadcast = drain(&aliceNode, aliceLink)
        deliver(broadcast + broadcast, to: &bobNode, over: bobLink, at: moment())
        deliver(broadcast, to: &aliceNode, over: aliceLink, at: moment())
        let lifetime = Mesh.Policy.standard.packetLifetime
        try aliceNode.send(Self.personal, to: nil, at: moment())
        deliver(drain(&aliceNode, aliceLink), to: &bobNode, over: bobLink, at: moment(lifetime + .seconds(1)))
        #expect(throws: MeshError.peerUnreachable) {
            try aliceNode.send(Self.personal, to: Identity().fingerprint, at: moment())
        }
        aliceNode.stop()
        #expect(throws: MeshError.notRunning) { try aliceNode.send(Self.personal, to: nil, at: moment()) }

        expectEntry(.info, "Queued a message for \(token(bob)) on 1 link(s)")
        expectEntry(.debug, "Received a message from \(token(alice)), 1 hop(s) away")
        expectEntry(.info, "Queued a broadcast on 1 link(s)")
        expectEntry(.debug, "Received a broadcast from \(token(alice)), 1 hop(s) away")
        expectEntry(.debug, "Didn't relay a packet: no neighbour is left to send it to")
        expectEntry(.debug, "Dropped a copy of a packet already taken")
        expectEntry(.debug, "Dropped a copy of this device's own packet")
        expectEntry(.debug, "Dropped a stale packet from \(token(aliceNode.peerID))")
        expectEntry(.warning, "Couldn't send a message: MeshError.peerUnreachable")
        expectEntry(.warning, "Couldn't send a broadcast: MeshError.notRunning")
        expectNothingPersonal()
    }

    @Test func relaysAreLoggedAndSoIsOneWhoseHopsRanOut() throws {
        var (aliceNode, bobNode) = linkedPair(policy: .standard, log: nodeLog)
        let carol = Mesh.LinkID.random()
        bobNode.openLink(carol, maximumDatagramLength: 512, at: moment())
        _ = drain(&bobNode, carol)
        try aliceNode.send(Self.personal, to: nil, at: moment())
        deliver(drain(&aliceNode, aliceLink), to: &bobNode, over: bobLink, at: moment())
        let later = moment(.seconds(1))
        bobNode.advance(to: later)
        let lastHop = Packet(
            kind: .message,
            id: 77,
            timestamp: later.timestamp,
            sender: aliceNode.peerID,
            recipient: nil,
            hopLimit: 1
        )
        bobNode.receive(
            try signedDatagram(lastHop, content: MessageContent.encoded(Self.personal), by: alice),
            over: bobLink,
            at: later
        )

        expectEntry(.debug, "Relaying a packet in")
        expectEntry(.debug, "Relayed a packet on 1 link(s)")
        expectEntry(.debug, "Didn't relay a packet: its hop limit ran out")
        expectNothingPersonal()
    }

    @Test func aMessageFromAnUnknownSenderIsHeldAndDroppedInTheEnd() throws {
        var aliceNode = makeNode(alice, seed: 1, log: nodeLog)
        aliceNode.openLink(aliceLink, maximumDatagramLength: 512, at: moment())
        _ = drain(&aliceNode, aliceLink)
        try aliceNode.send(Self.personal, to: nil, at: moment())
        let message = drain(&aliceNode, aliceLink)
        var bobNode = makeNode(bob, seed: 2, log: nodeLog)
        bobNode.openLink(bobLink, maximumDatagramLength: 512, at: moment())
        deliver(message + message, to: &bobNode, over: bobLink, at: moment())
        bobNode.advance(to: moment(Mesh.Policy.standard.peerTimeout))

        expectEntry(.debug, "Holding a message until its sender announces itself: 1 held")
        expectEntry(.debug, "Dropped a copy of a message held already")
        expectEntry(.debug, "Dropped 1 message(s) whose sender never announced itself")
        expectNothingPersonal()
    }

    @Test func aMessageWhoseFragmentsStopComingIsDropped() throws {
        var aliceNode = makeNode(alice, seed: 1, log: nodeLog)
        var bobNode = makeNode(bob, seed: 2, log: nodeLog)
        aliceNode.openLink(aliceLink, maximumDatagramLength: 64, at: moment())
        bobNode.openLink(bobLink, maximumDatagramLength: 64, at: moment())
        exchange(&aliceNode, aliceLink, &bobNode, bobLink, at: moment())
        try aliceNode.send(Data(count: 1_000), to: nil, at: moment())
        let fragments = drain(&aliceNode, aliceLink)
        #expect(fragments.count > 1)
        bobNode.receive(fragments[0], over: bobLink, at: moment())
        bobNode.advance(to: moment(Mesh.Policy.standard.fragmentTimeout))

        expectEntry(.debug, "Dropped 1 message(s) whose fragments stopped coming")
        expectNothingPersonal()
    }

    // MARK: The mesh

    @Test func aMeshLogsItsLifeItsRadioAndWhatItSends() async throws {
        let clock = ManualClock(startDate: testStartDate)
        let airspace = InMemoryAirspace()
        let radioA = await airspace.makeRadio()
        let radioB = await airspace.makeRadio()
        let meshA = makeMesh(on: radioA, identity: alice, clock: clock, seed: 1)
        let meshB = makeMesh(on: radioB, identity: bob, clock: clock, seed: 2)
        await meshA.start()
        await meshA.start()
        _ = await first(in: meshA.stateUpdates()) { $0.availability == .available }
        await #expect(throws: MeshError.notConnected) { try await meshA.broadcast(Self.personal) }
        await meshB.start()
        await airspace.connect(radioA, radioB)
        _ = await first(in: meshA.stateUpdates()) { $0.neighbors.count == 1 }
        try await meshA.broadcast(Self.personal)
        try await meshA.send(Self.personal, to: bob.fingerprint)
        try await meshA.setAnnouncement(Data("alice".utf8))
        await meshA.stop()
        await meshA.stop()

        expectEntry(.info, "Started")
        expectEntry(.debug, "Asked to start while running: nothing to do")
        expectEntry(.notice, "Radio is available")
        expectEntry(.debug, "Now running, radio available, 0 peer(s) in reach")
        expectEntry(.warning, "Couldn't send a broadcast: MeshError.notConnected")
        expectEntry(.info, "Queued a broadcast on 1 link(s)")
        expectEntry(.info, "Queued a message for \(token(bob)) on 1 link(s)")
        expectEntry(.notice, "Changed the announcement: announcing it now")
        expectEntry(.info, "Stopped")
        expectEntry(.debug, "Asked to stop while stopped: nothing to do")
        expectNothingPersonal()
    }

    @Test func aStartThatGivesWayToALaterOneIsLogged() async throws {
        let airspace = InMemoryAirspace()
        let held = HeldStartRadio(wrapping: await airspace.makeRadio())
        let mesh = makeMesh(on: held, identity: alice, clock: ManualClock(startDate: testStartDate), seed: 1)
        let firstStart = Task { await mesh.start() }
        await held.waitForStarts(count: 1)
        await mesh.stop()
        let secondStart = Task { await mesh.start() }
        await held.waitForStarts(count: 2)
        held.releaseLatestStart()
        await secondStart.value
        held.releaseLatestStart()
        await firstStart.value

        expectEntry(.debug, "A start gave way to a stop or start that came while the radio started")
        expectNothingPersonal()
    }

    // MARK: What doesn't log

    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitMesh")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /mesh(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

// MARK: - Helpers

extension LogCoverageTests {
    func makeMesh(
        on radio: some Mesh.Radio,
        identity: Identity,
        clock: ManualClock,
        seed: UInt64
    ) -> Mesh {
        Mesh(
            radio: radio,
            identity: identity,
            announcement: Data("alice".utf8),
            policy: .immediateRelays,
            clock: clock,
            now: { clock.date },
            random: SeededRandomNumberGenerator(seed: seed),
            log: log
        )
    }

    /// Expects an entry at `level` under "mesh" whose message holds `fragment`.
    func expectEntry(_ level: LogLevel, _ fragment: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == "mesh" && entry.message.contains(fragment)
        }
        #expect(found, "No \(String(describing: level)) entry says \"\(fragment)\"", sourceLocation: sourceLocation)
    }

    /// Expects the test to have logged, every entry to be under "mesh", and no message to show a payload, an
    /// announcement, a fingerprint or a link's ID.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        let hidden = ["alice", alice.fingerprint.hexEncodedString(), bob.fingerprint.hexEncodedString()]
            + [aliceLink, bobLink].map(\.rawValue.uuidString)
        for entry in entries {
            #expect(entry.category == "mesh", "\(entry.category)", sourceLocation: sourceLocation)
            for text in hidden {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "Mesh": "mesh",
        "BluetoothRadio": "mesh.bluetooth"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "MeshError": "A value: the error this kit throws, which the mesh logs as its case.",
        "InMemoryAirspace": "A stand-in for tests and previews: fakes don't log.",
        "InMemoryRadio": "A stand-in for tests and previews: fakes don't log."
    ]

    /// Branches that log but that no test here brings about. The Bluetooth radio's need Core Bluetooth and a device
    /// in range. A failed write and a writer stopped by a closing link race the radio's own task. A full queue, relays
    /// dropped to make room, more relays or held messages than the node keeps, a relay left to others by chance, an
    /// older announce and a peer left out for its neighbour's share are driven by the node's own tests of those limits
    /// and choices, which run without a log. Signing fails only with a broken key, and a link leads back to this device
    /// or carries its own announce only when the radio links the device to itself.
    static let undriven = [
        "mesh.bluetooth: every entry",
        "mesh: A write to <link> failed",
        "mesh: Stopped writing to <link>",
        "mesh: The queue on <link> is full: turned away a frame of this device's own",
        "mesh: Dropped relays waiting on <link>, to make room for a more urgent frame",
        "mesh: Dropped a relay: <count> wait already",
        "mesh: Dropped a relay on <count> full link(s)",
        "mesh: Dropped the oldest held message: more than <count> were held",
        "mesh: Left a relay to the other <count> neighbours, by chance",
        "mesh: Dropped an announce from <peer> older than the last one taken",
        "mesh: Left out a peer: its neighbour holds its share of the peers known",
        "mesh: Couldn't answer a link's challenge",
        "mesh: Couldn't sign an announce",
        "mesh: <link> leads back to this device",
        "mesh: Dropped this device's own announce, under an earlier peer ID"
    ]
}
