import Foundation
import NamusKitIdentity
@testable import NamusKitMesh
import Testing

/// Meshes whose shape or clocks put relaying and peer tracking to the test: bridges, rings, links that close while
/// other routes remain, and clocks that are set back.
@Suite struct MeshRoutingScenarioTests {
    let interval = Mesh.Policy.standard.announceInterval

    @Test func aDeviceThatMovesAwayStopsBeingANeighbourAtOnceAndLeavesAfterTheTimeout() {
        var mesh = Simulation()
        let devices = mesh.addDevices(3)
        mesh.connect(devices[0], devices[1])
        let farLink = mesh.connect(devices[1], devices[2])
        mesh.advance(by: interval * 1.2)
        #expect(mesh.peer(of: 0, for: 2) != nil)
        mesh.disconnect(farLink)
        #expect(mesh.peer(of: 1, for: 2)?.isNeighbor == false)
        #expect(mesh.peer(of: 0, for: 2) != nil, "device 0 hasn't heard yet")
        mesh.advance(by: Mesh.Policy.standard.peerTimeout)
        #expect(mesh.peer(of: 1, for: 2) == nil)
        #expect(mesh.peer(of: 0, for: 2) == nil)
        #expect(mesh.peer(of: 0, for: 1) != nil, "a neighbour stays while its link is open")
    }

    @Test(arguments: [UInt64(1), 11, 21, 31, 41, 51, 61, 71])
    func aBridgeDeviceRelaysPastNeighboursThatAlreadyHaveThePacket(firstSeed: UInt64) throws {
        // Devices 0, 1 and 2 are all in range of each other; device 3 is in range of device 2 alone.
        var mesh = Simulation(firstSeed: firstSeed)
        let devices = mesh.addDevices(4)
        mesh.connect(devices[0], devices[1])
        mesh.connect(devices[0], devices[2])
        mesh.connect(devices[1], devices[2])
        mesh.connect(devices[2], devices[3])
        mesh.advance(by: interval * 1.2)
        try mesh.broadcast(Data("everyone".utf8), from: devices[0])
        mesh.advance(by: .seconds(2))
        #expect(mesh.payloads(of: devices[3]) == [Data("everyone".utf8)])
        try mesh.send(Data("just 3".utf8), from: devices[0], to: devices[3])
        mesh.advance(by: .seconds(2))
        #expect(mesh.payloads(of: devices[3]) == [Data("everyone".utf8), Data("just 3".utf8)])
        #expect(mesh.payloads(of: devices[1]) == [Data("everyone".utf8)])
    }

    @Test func aRingKeepsItsPeersSteadyWhileAnnouncesRaceAlongBothWays() {
        // Around a ring of five, each device two hops away is also three hops away the other way round.
        var mesh = Simulation()
        let devices = mesh.addDevices(5)
        mesh.connectChain(devices)
        mesh.connect(devices[4], devices[0])
        mesh.advance(by: interval * 3)
        let changesBefore = mesh.devices.map(\.peerChanges)
        mesh.advance(by: .seconds(60))
        #expect(mesh.devices.map(\.peerChanges) == changesBefore)
        #expect(mesh.peer(of: devices[0], for: devices[2])?.hopCount == 2)
        #expect(mesh.peer(of: devices[0], for: devices[3])?.hopCount == 2)
    }

    @Test func aPeerStillReachedThroughOthersStaysWhenItsLinkCloses() throws {
        var mesh = Simulation()
        let devices = mesh.addDevices(3)
        mesh.connect(devices[0], devices[1])
        mesh.connect(devices[1], devices[2])
        let shortcut = mesh.connect(devices[0], devices[2])
        mesh.advance(by: interval * 1.2)
        mesh.disconnect(shortcut)
        #expect(mesh.peer(of: 0, for: 2)?.isNeighbor == false)
        try mesh.send(Data("the long way".utf8), from: devices[0], to: devices[2])
        mesh.advance(by: .seconds(1))
        #expect(mesh.payloads(of: devices[2]) == [Data("the long way".utf8)])
        mesh.advance(by: Mesh.Policy.standard.peerTimeout * 2)
        #expect(mesh.peer(of: 0, for: 2)?.hopCount == 2, "its announces through device 1 keep it")
    }

    @Test func aDeviceWhoseClockIsSetBackIsStillFollowedThroughItsNextPeerID() throws {
        var policy = Mesh.Policy.standard
        policy.peerIDLifetime = .seconds(40)
        var mesh = Simulation()
        let drifting = mesh.addDevice(policy: policy, clockOffset: .seconds(60))
        let other = mesh.addDevice(policy: policy)
        mesh.connect(drifting, other)
        mesh.advance(by: .seconds(20))
        // An automatic time fix sets the clock back a minute; then the device takes a new peer ID.
        mesh.setClockOffset(.zero, of: drifting)
        mesh.advance(by: .seconds(25))
        try mesh.broadcast(Data("after the fix".utf8), from: drifting)
        mesh.advance(by: .seconds(1))
        #expect(mesh.payloads(of: other) == [Data("after the fix".utf8)])
        #expect(mesh.peer(of: other, for: drifting) != nil)
    }
}
