import Foundation
import NamusKitIdentity
@testable import NamusKitMesh
import NamusKitTesting
import Testing

/// Meshes on in-memory radios, as an app runs them: real actors and streams, with a test clock.
@Suite(.timeLimit(.minutes(1)))
struct MeshTests {
    let clock = ManualClock(startDate: testStartDate)
    let airspace = InMemoryAirspace()

    func makeMesh(
        on radio: some Mesh.Radio,
        identity: Identity = Identity(),
        announcement: Data = Data(),
        policy: Mesh.Policy = .immediateRelays,
        seed: UInt64
    ) -> Mesh {
        let clock = clock
        return Mesh(
            radio: radio,
            identity: identity,
            announcement: announcement,
            policy: policy,
            clock: clock,
            now: { clock.date },
            random: SeededRandomNumberGenerator(seed: seed),
            log: .disabled
        )
    }

    /// Waits until `mesh` reaches at least `count` peers, or none when `count` is 0.
    func waitForPeers(_ count: Int, of mesh: Mesh) async -> Mesh.State? {
        await first(in: mesh.stateUpdates()) { count == 0 ? $0.peers.isEmpty : $0.peers.count >= count }
    }

    /// Waits until `mesh` has no neighbours left.
    func waitForNoNeighbours(of mesh: Mesh) async -> Mesh.State? {
        await first(in: mesh.stateUpdates()) { $0.neighbors.isEmpty }
    }

    @Test func twoMeshesInRangeFindEachOther() async throws {
        let alice = Identity()
        let bob = Identity()
        let radioA = await airspace.makeRadio()
        let radioB = await airspace.makeRadio()
        await airspace.connect(radioA, radioB)
        let meshA = makeMesh(on: radioA, identity: alice, announcement: Data("Alice".utf8), seed: 1)
        let meshB = makeMesh(on: radioB, identity: bob, seed: 2)
        await meshA.start()
        await meshB.start()

        // The announce can come a moment before the proof that ties the link to Alice.
        let state = try #require(await first(in: meshB.stateUpdates()) { $0.neighbors.count == 1 })
        #expect(state.isRunning)
        #expect(state.isScanning)
        #expect(state.availability == .available)
        #expect(state.peers.first?.identity == alice.publicIdentity)
        #expect(state.peers.first?.announcement == Data("Alice".utf8))
        #expect(state.neighbors.count == 1)
        #expect(await waitForPeers(1, of: meshA)?.peers.first?.identity == bob.publicIdentity)
    }

    @Test func aBroadcastCrossesAChainOfMeshes() async throws {
        let radios = [await airspace.makeRadio(), await airspace.makeRadio(), await airspace.makeRadio()]
        await airspace.connect(radios[0], radios[1])
        await airspace.connect(radios[1], radios[2])
        let alice = Identity()
        let meshes = [
            makeMesh(on: radios[0], identity: alice, seed: 1),
            makeMesh(on: radios[1], seed: 2),
            makeMesh(on: radios[2], seed: 3)
        ]
        let received = meshes[2].messages()
        for mesh in meshes {
            await mesh.start()
        }
        // The far ends learn of each other from their periodic announces.
        _ = await waitForPeers(1, of: meshes[0])
        _ = await waitForPeers(1, of: meshes[2])
        clock.advance(by: Mesh.Policy.standard.announceInterval * 1.2)
        let state = try #require(await waitForPeers(2, of: meshes[2]))
        #expect(state.peers.first { $0.identity == alice.publicIdentity }?.hopCount == 2)

        try await meshes[0].broadcast(Data("hello, far end".utf8))
        let message = try #require(await first(in: received) { _ in true })
        #expect(message.payload == Data("hello, far end".utf8))
        #expect(message.sender == alice.publicIdentity)
        #expect(message.hopCount == 2)
        #expect(message.isBroadcast)
    }

    @Test func aLongMessageArrivesWholeOverShortDatagrams() async throws {
        let radioA = await airspace.makeRadio(maximumDatagramLength: 20)
        let radioB = await airspace.makeRadio()
        await airspace.connect(radioA, radioB)
        let bob = Identity()
        let meshA = makeMesh(on: radioA, seed: 1)
        let meshB = makeMesh(on: radioB, identity: bob, seed: 2)
        let received = meshB.messages()
        await meshA.start()
        await meshB.start()
        _ = await waitForPeers(1, of: meshA)
        _ = await waitForPeers(1, of: meshB)

        let payload = Data.pattern(count: 2_000)
        try await meshA.send(payload, to: bob.fingerprint)
        let message = try #require(await first(in: received) { _ in true })
        #expect(message.payload == payload)
        #expect(!message.isBroadcast)
    }

    @Test func switchingTheRadioOffDropsPeersUntilItComesBack() async throws {
        let radioA = await airspace.makeRadio()
        let radioB = await airspace.makeRadio()
        await airspace.connect(radioA, radioB)
        let meshA = makeMesh(on: radioA, seed: 1)
        let meshB = makeMesh(on: radioB, seed: 2)
        await meshA.start()
        await meshB.start()
        _ = await waitForPeers(1, of: meshA)

        let states = meshA.stateUpdates()
        await airspace.setAvailability(.poweredOff, of: radioA)
        let off = try #require(await first(in: states) { $0.availability == .poweredOff })
        #expect(off.peers.isEmpty)
        #expect(!off.isScanning)
        await #expect(throws: MeshError.notConnected) { try await meshA.broadcast(Data([1])) }

        await airspace.setAvailability(.available, of: radioA)
        let back = try #require(await first(in: states) { $0.availability == .available && $0.peers.count == 1 })
        #expect(back.isScanning)
    }

    @Test func anUnauthorizedRadioShowsInTheState() async throws {
        let radio = await airspace.makeRadio()
        await airspace.setAvailability(.unauthorized, of: radio)
        let mesh = makeMesh(on: radio, seed: 1)
        await mesh.start()
        let state = try #require(await first(in: mesh.stateUpdates()) { $0.availability == .unauthorized })
        #expect(state.isRunning)
        #expect(!state.isScanning)
    }

    @Test func aMeshThatMovesOutOfRangeStopsBeingANeighbourAndLeavesAfterThePeerTimeout() async throws {
        let radioA = await airspace.makeRadio()
        let radioB = await airspace.makeRadio()
        await airspace.connect(radioA, radioB)
        let meshA = makeMesh(on: radioA, seed: 1)
        let meshB = makeMesh(on: radioB, seed: 2)
        await meshA.start()
        await meshB.start()
        _ = await first(in: meshA.stateUpdates()) { $0.neighbors.count == 1 }
        await airspace.disconnect(radioA, radioB)
        let away = try #require(await waitForNoNeighbours(of: meshA))
        #expect(away.peers.count == 1, "another device may still reach it")
        clock.advance(by: Mesh.Policy.standard.peerTimeout)
        #expect(await waitForPeers(0, of: meshA)?.peers.isEmpty == true)
    }

    @Test func aStoppedMeshSendsNothingAndCanStartAgain() async throws {
        let radioA = await airspace.makeRadio()
        let radioB = await airspace.makeRadio()
        await airspace.connect(radioA, radioB)
        let meshA = makeMesh(on: radioA, seed: 1)
        let meshB = makeMesh(on: radioB, seed: 2)
        await meshA.start()
        await meshB.start()
        _ = await waitForPeers(1, of: meshA)

        await meshA.stop()
        let stopped = await meshA.state
        #expect(!stopped.isRunning)
        #expect(stopped.peers.isEmpty)
        await #expect(throws: MeshError.notRunning) { try await meshA.broadcast(Data([1])) }
        #expect(await waitForNoNeighbours(of: meshB) != nil, "the other side sees the link close")

        await meshA.start()
        #expect(await waitForPeers(1, of: meshA) != nil)
    }

    @Test func aStartStillWaitingOnTheRadioGivesWayToALaterStopAndStart() async throws {
        let radioA = await airspace.makeRadio()
        let radioB = await airspace.makeRadio()
        await airspace.connect(radioA, radioB)
        let held = HeldStartRadio(wrapping: radioA)
        let meshA = makeMesh(on: held, seed: 1)
        let meshB = makeMesh(on: radioB, seed: 2)
        await meshB.start()

        let firstStart = Task { await meshA.start() }
        await held.waitForStarts(count: 1)
        await meshA.stop()
        let secondStart = Task { await meshA.start() }
        await held.waitForStarts(count: 2)
        // The later start's radio comes back first; the earlier one, whose events ended at the stop, comes back last
        // and must not take the radio's events from the later one.
        held.releaseLatestStart()
        await secondStart.value
        held.releaseLatestStart()
        await firstStart.value
        #expect(held.startCount == 2)
        #expect(await waitForPeers(1, of: meshA) != nil)
        try await meshA.broadcast(Data("still listening".utf8))
    }

    @Test func aMeshReleasedWhileRunningStopsItsRadio() async throws {
        let radioA = await airspace.makeRadio()
        let radioB = await airspace.makeRadio()
        await airspace.connect(radioA, radioB)
        let meshB = makeMesh(on: radioB, seed: 2)
        await meshB.start()
        var meshA: Mesh? = makeMesh(on: radioA, seed: 1)
        await meshA?.start()
        _ = await waitForPeers(1, of: meshB)
        meshA = nil
        #expect(await waitForNoNeighbours(of: meshB) != nil, "the released mesh's radio stopped")
    }

    @Test func sendingToAPeerOutOfReachFails() async throws {
        let radioA = await airspace.makeRadio()
        let radioB = await airspace.makeRadio()
        await airspace.connect(radioA, radioB)
        let meshA = makeMesh(on: radioA, seed: 1)
        let meshB = makeMesh(on: radioB, seed: 2)
        await meshA.start()
        await meshB.start()
        _ = await waitForPeers(1, of: meshA)
        await #expect(throws: MeshError.peerUnreachable) {
            try await meshA.send(Data([1]), to: Identity().fingerprint)
        }
    }

    @Test func everyMessageStreamGetsEveryMessage() async throws {
        let radioA = await airspace.makeRadio()
        let radioB = await airspace.makeRadio()
        await airspace.connect(radioA, radioB)
        let meshA = makeMesh(on: radioA, seed: 1)
        let meshB = makeMesh(on: radioB, seed: 2)
        let inbox = meshB.messages()
        let otherInbox = meshB.messages()
        await meshA.start()
        await meshB.start()
        _ = await waitForPeers(1, of: meshA)
        _ = await waitForPeers(1, of: meshB)
        try await meshA.broadcast(Data("one".utf8))
        try await meshA.broadcast(Data("two".utf8))
        #expect(await prefix(2, of: inbox).map(\.payload) == [Data("one".utf8), Data("two".utf8)])
        #expect(await prefix(2, of: otherInbox).map(\.payload) == [Data("one".utf8), Data("two".utf8)])
    }

    @Test func aNewAnnouncementReachesPeers() async throws {
        let radioA = await airspace.makeRadio()
        let radioB = await airspace.makeRadio()
        await airspace.connect(radioA, radioB)
        let meshA = makeMesh(on: radioA, announcement: Data("before".utf8), seed: 1)
        let meshB = makeMesh(on: radioB, seed: 2)
        await meshA.start()
        await meshB.start()
        _ = await waitForPeers(1, of: meshB)
        clock.advance(by: .seconds(1))
        try await meshA.setAnnouncement(Data("after".utf8))
        let state = await first(in: meshB.stateUpdates()) { $0.peers.first?.announcement == Data("after".utf8) }
        #expect(state != nil)
        await #expect(throws: MeshError.payloadTooLarge(length: 600, maximum: 512)) {
            try await meshA.setAnnouncement(.pattern(count: 600))
        }
    }
}

@Suite(.timeLimit(.minutes(1)))
struct InMemoryAirspaceTests {
    @Test func aLinkOpensOnceBothRadiosStartAndCarriesDatagramsBothWays() async throws {
        let airspace = InMemoryAirspace()
        let radioA = await airspace.makeRadio(maximumDatagramLength: 100)
        let radioB = await airspace.makeRadio(maximumDatagramLength: 50)
        await airspace.connect(radioA, radioB)
        let eventsA = await radioA.start()
        let eventsB = await radioB.start()

        let openedA = try #require(await first(in: eventsA) { if case .linkOpened = $0 { true } else { false } })
        let openedB = try #require(await first(in: eventsB) { if case .linkOpened = $0 { true } else { false } })
        guard case .linkOpened(let linkA, let lengthA) = openedA,
              case .linkOpened(let linkB, let lengthB) = openedB
        else {
            Issue.record("No links")
            return
        }
        #expect(lengthA == 50, "the shorter of the two")
        #expect(lengthB == 50)

        try await radioA.send(Data("ping".utf8), over: linkA)
        #expect(await first(in: eventsB) { _ in true } == .received(Data("ping".utf8), over: linkB))
        try await radioB.send(Data("pong".utf8), over: linkB)
        #expect(await first(in: eventsA) { _ in true } == .received(Data("pong".utf8), over: linkA))
        #expect(await airspace.deliveredDatagramCount == 2)

        await airspace.disconnect(radioA, radioB)
        #expect(await first(in: eventsA) { _ in true } == .linkClosed(linkA))
        await #expect(throws: MeshError.linkClosed) { try await radioA.send(Data([1]), over: linkA) }
    }

    @Test func stoppingARadioClosesItsLinksAndEndsItsEvents() async throws {
        let airspace = InMemoryAirspace()
        let radioA = await airspace.makeRadio()
        let radioB = await airspace.makeRadio()
        await airspace.connect(radioA, radioB)
        let eventsA = await radioA.start()
        let eventsB = await radioB.start()
        _ = await first(in: eventsB) { if case .linkOpened = $0 { true } else { false } }
        await radioA.stop()
        #expect(await first(in: eventsB) { if case .linkClosed = $0 { true } else { false } } != nil)
        var remaining: [Mesh.RadioEvent] = []
        for await event in eventsA {
            remaining.append(event)
        }
        #expect(remaining.last.map { if case .linkClosed = $0 { true } else { false } } == true)
    }

    @Test func aStartedRadioFirstReportsItsAvailability() async throws {
        let airspace = InMemoryAirspace()
        let radio = await airspace.makeRadio()
        await airspace.setAvailability(.poweredOff, of: radio)
        let events = await radio.start()
        #expect(await first(in: events) { _ in true } == .availabilityChanged(.poweredOff))
    }
}
