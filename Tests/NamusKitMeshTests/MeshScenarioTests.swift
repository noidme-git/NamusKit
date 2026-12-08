import Foundation
import NamusKitIdentity
@testable import NamusKitMesh
import Testing

/// Many devices on one timeline, as people carry phones around: chains, rings, crowds and devices coming and going.
@Suite struct MeshScenarioTests {
    let interval = Mesh.Policy.standard.announceInterval

    // MARK: Discovery

    @Test func aChainLearnsEveryDeviceAndHowFarAway() throws {
        var mesh = Simulation()
        let devices = mesh.addDevices(4)
        mesh.connectChain(devices)
        mesh.advance(by: interval * 1.2)
        for device in devices {
            #expect(mesh.peers(of: device).count == 3)
        }
        #expect(mesh.peer(of: 0, for: 1)?.hopCount == 1)
        #expect(mesh.peer(of: 0, for: 2)?.hopCount == 2)
        #expect(mesh.peer(of: 0, for: 3)?.hopCount == 3)
        #expect(mesh.peer(of: 3, for: 0)?.hopCount == 3)
    }

    @Test func aNewLinkIntroducesEachSideToTheOtherAtOnce() {
        var mesh = Simulation()
        let devices = mesh.addDevices(3)
        mesh.connect(devices[0], devices[1])
        mesh.connect(devices[1], devices[2])
        mesh.advance(by: .seconds(1))
        // The new device's announce crosses the new link and is relayed on; its neighbour's comes back.
        #expect(mesh.peer(of: 0, for: 2)?.hopCount == 2)
        #expect(mesh.peer(of: 2, for: 1)?.hopCount == 1)
    }

    @Test func peersCarryWhatTheyAnnounce() {
        var mesh = Simulation()
        let alice = mesh.addDevice(announcement: Data("Alice".utf8))
        let bob = mesh.addDevice()
        mesh.connect(alice, bob)
        #expect(mesh.peer(of: bob, for: alice)?.announcement == Data("Alice".utf8))
        #expect(mesh.peer(of: alice, for: bob)?.announcement == Data())
    }

    // MARK: Messages

    @Test func aBroadcastReachesEveryDeviceOnceAndNotItsSender() throws {
        var mesh = Simulation()
        let devices = mesh.addDevices(5)
        mesh.connectChain(devices)
        mesh.advance(by: interval * 1.2)
        try mesh.broadcast(Data("hello".utf8), from: devices[0])
        mesh.advance(by: .seconds(2))
        #expect(mesh.payloads(of: devices[0]).isEmpty)
        for device in devices.dropFirst() {
            #expect(mesh.payloads(of: device) == [Data("hello".utf8)])
        }
        let last = try #require(mesh.messages(of: devices[4]).first)
        #expect(last.sender == mesh.devices[devices[0]].identity.publicIdentity)
        #expect(last.isBroadcast)
        #expect(last.hopCount == 4)
    }

    @Test func aRingDeliversEachBroadcastOnceAtEveryDevice() throws {
        var mesh = Simulation()
        let devices = mesh.addDevices(6)
        mesh.connectChain(devices)
        mesh.connect(devices[5], devices[0])
        mesh.advance(by: interval * 1.2)
        for device in devices {
            try mesh.broadcast(Data([UInt8(device)]), from: device)
        }
        mesh.advance(by: .seconds(2))
        for device in devices {
            #expect(mesh.messages(of: device).count == 5)
            #expect(Set(mesh.payloads(of: device)).count == 5)
            #expect(!mesh.payloads(of: device).contains(Data([UInt8(device)])))
        }
    }

    @Test func aMessageToOnePeerIsDeliveredThereOnly() throws {
        var mesh = Simulation()
        let devices = mesh.addDevices(4)
        mesh.connectChain(devices)
        mesh.advance(by: interval * 1.2)
        try mesh.send(Data("for 3".utf8), from: devices[0], to: devices[3])
        mesh.advance(by: .seconds(2))
        #expect(mesh.payloads(of: devices[1]).isEmpty)
        #expect(mesh.payloads(of: devices[2]).isEmpty)
        let message = try #require(mesh.messages(of: devices[3]).first)
        #expect(message.payload == Data("for 3".utf8))
        #expect(!message.isBroadcast)
        #expect(message.hopCount == 3)
    }

    @Test func aMessageToANeighbourGoesOverItsLinkOnly() throws {
        var mesh = Simulation()
        let hub = mesh.addDevice()
        let spokes = mesh.addDevices(3)
        for spoke in spokes {
            mesh.connect(hub, spoke)
        }
        mesh.advance(by: interval * 1.2)
        let before = mesh.datagramCount
        try mesh.send(Data("just you".utf8), from: hub, to: spokes[0])
        mesh.advance(by: .seconds(2))
        #expect(mesh.datagramCount - before == 1)
        #expect(mesh.payloads(of: spokes[0]) == [Data("just you".utf8)])
    }

    // MARK: Hops

    @Test func aBroadcastStopsAtTheHopLimit() throws {
        var mesh = Simulation()
        let devices = mesh.addDevices(9)
        mesh.connectChain(devices)
        mesh.advance(by: interval * 1.2)
        try mesh.broadcast(Data("far".utf8), from: devices[0])
        mesh.advance(by: .seconds(5))
        for device in devices[1 ... 7] {
            #expect(mesh.payloads(of: device) == [Data("far".utf8)], "device \(device) is within 7 hops")
        }
        #expect(mesh.payloads(of: devices[8]).isEmpty, "8 hops is one too many")
        #expect(mesh.peer(of: devices[8], for: devices[0]) == nil, "announces stop there too")
    }

    @Test func aDeviceHoldsPacketsToItsOwnHopLimit() throws {
        var mesh = Simulation()
        var generous = Mesh.Policy.standard
        generous.maximumHops = 30
        var strict = Mesh.Policy.standard
        strict.maximumHops = 2
        let sender = mesh.addDevice(policy: generous)
        let relay = mesh.addDevice(policy: strict)
        let others = mesh.addDevices(3, policy: generous)
        mesh.connectChain([sender, relay] + others)
        mesh.advance(by: interval * 1.2)
        try mesh.broadcast(Data("x".utf8), from: sender)
        mesh.advance(by: .seconds(5))
        #expect(mesh.payloads(of: relay).count == 1)
        #expect(mesh.payloads(of: others[0]).count == 1, "the relay sent it on once, with one hop left")
        #expect(mesh.payloads(of: others[1]).isEmpty)
    }

    // MARK: Fragments

    @Test(arguments: [20, 64, 185])
    func aLongMessageCrossesShortLinksInFragments(maximumDatagramLength: Int) throws {
        var mesh = Simulation()
        let devices = mesh.addDevices(3)
        mesh.connectChain(devices, maximumDatagramLength: maximumDatagramLength)
        mesh.advance(by: interval * 1.2)
        let payload = Data.pattern(count: 4_000)
        try mesh.send(payload, from: devices[0], to: devices[2])
        mesh.advance(by: .seconds(2))
        #expect(mesh.payloads(of: devices[2]) == [payload])
        #expect(mesh.devices.allSatisfy { $0.node.fragmentedPacketCount == 0 })
    }

    @Test func linksOfDifferentLengthsMix() throws {
        var mesh = Simulation()
        let devices = mesh.addDevices(3)
        mesh.connect(devices[0], devices[1], maximumDatagramLength: 512)
        mesh.connect(devices[1], devices[2], maximumDatagramLength: 23)
        mesh.advance(by: interval * 1.2)
        let payload = Data.pattern(count: 1_500)
        try mesh.broadcast(payload, from: devices[0])
        mesh.advance(by: .seconds(2))
        #expect(mesh.payloads(of: devices[1]) == [payload])
        #expect(mesh.payloads(of: devices[2]) == [payload])
    }

    @Test func aMessageMissingAFragmentIsDroppedAfterTheTimeout() throws {
        var mesh = Simulation()
        let devices = mesh.addDevices(2)
        mesh.connect(devices[0], devices[1], maximumDatagramLength: 100)
        mesh.advance(by: interval * 1.2)
        var fragmentsSeen = 0
        mesh.isLost = { _, _, datagram in
            guard case .fragment = Datagram(decoding: datagram) else { return false }
            fragmentsSeen += 1
            return fragmentsSeen == 3
        }
        try mesh.broadcast(.pattern(count: 1_000), from: devices[0])
        #expect(mesh.payloads(of: devices[1]).isEmpty)
        #expect(mesh.devices[devices[1]].node.fragmentedPacketCount == 1)
        mesh.advance(by: Mesh.Policy.standard.fragmentTimeout)
        #expect(mesh.devices[devices[1]].node.fragmentedPacketCount == 0)
        // The next message goes through whole.
        mesh.isLost = { _, _, _ in false }
        try mesh.broadcast(.pattern(count: 1_000), from: devices[0])
        #expect(mesh.payloads(of: devices[1]) == [.pattern(count: 1_000)])
    }

    // MARK: Flood control

    @Test func inACrowdADeviceSkipsTheRelayANeighbourAlreadyMade() throws {
        var policy = Mesh.Policy.standard
        policy.minimumRelayProbability = 1
        var mesh = Simulation()
        let devices = mesh.addDevices(6, policy: policy)
        for (index, first) in devices.enumerated() {
            for second in devices[(index + 1)...] {
                mesh.connect(first, second)
            }
        }
        mesh.advance(by: interval * 1.2)
        let before = mesh.datagramCount
        try mesh.broadcast(Data("crowd".utf8), from: devices[0])
        mesh.advance(by: .seconds(2))
        for device in devices.dropFirst() {
            #expect(mesh.payloads(of: device) == [Data("crowd".utf8)])
        }
        // The sender writes 5; the first relay writes 4; everyone else hears that relay before their own is due.
        #expect(mesh.datagramCount - before == 9)
        #expect(mesh.devices.allSatisfy { $0.node.scheduledRelayCount == 0 })
    }

    @Test func twoLinksToOneDeviceCarryEachPacketOnce() throws {
        var mesh = Simulation()
        let devices = mesh.addDevices(2)
        mesh.connect(devices[0], devices[1])
        mesh.connect(devices[0], devices[1])
        mesh.advance(by: interval * 1.2)
        let before = mesh.datagramCount
        try mesh.broadcast(Data("once".utf8), from: devices[0])
        mesh.advance(by: .seconds(2))
        #expect(mesh.datagramCount - before == 1)
        #expect(mesh.payloads(of: devices[1]) == [Data("once".utf8)])
        #expect(mesh.peers(of: devices[1]).count == 1)
    }

    // MARK: Coming and going

    @Test func aDeviceThatMovesAwayLeavesItsNeighbourAtOnceAndOthersAfterTheTimeout() {
        var mesh = Simulation()
        let devices = mesh.addDevices(3)
        mesh.connect(devices[0], devices[1])
        let farLink = mesh.connect(devices[1], devices[2])
        mesh.advance(by: interval * 1.2)
        #expect(mesh.peer(of: 0, for: 2) != nil)
        mesh.disconnect(farLink)
        #expect(mesh.peer(of: 1, for: 2) == nil)
        #expect(mesh.peer(of: 0, for: 2) != nil, "device 0 hasn't heard yet")
        mesh.advance(by: Mesh.Policy.standard.peerTimeout)
        #expect(mesh.peer(of: 0, for: 2) == nil)
        #expect(mesh.peer(of: 0, for: 1) != nil, "a neighbour stays while its link is open")
    }

    @Test func aDeviceThatComesBackIsKnownAgain() {
        var mesh = Simulation()
        let devices = mesh.addDevices(2)
        let link = mesh.connect(devices[0], devices[1])
        mesh.disconnect(link)
        #expect(mesh.peers(of: devices[0]).isEmpty)
        mesh.connect(devices[0], devices[1])
        #expect(mesh.peer(of: devices[0], for: devices[1])?.hopCount == 1)
    }

    @Test func peersFollowADeviceThroughItsPeerIDChanges() throws {
        var policy = Mesh.Policy.standard
        policy.peerIDLifetime = .seconds(120)
        var mesh = Simulation()
        let devices = mesh.addDevices(3, policy: policy)
        mesh.connectChain(devices)
        let firstID = mesh.devices[devices[2]].node.peerID
        mesh.advance(by: .seconds(400))
        #expect(mesh.devices[devices[2]].node.peerID != firstID)
        #expect(mesh.peers(of: devices[0]).count == 2)
        try mesh.send(Data("still there?".utf8), from: devices[0], to: devices[2])
        mesh.advance(by: .seconds(1))
        #expect(mesh.payloads(of: devices[2]) == [Data("still there?".utf8)])
    }

    @Test func clocksAFewSecondsApartStillMesh() throws {
        var mesh = Simulation()
        let fast = mesh.addDevice(clockOffset: .seconds(30))
        let slow = mesh.addDevice(clockOffset: .seconds(-30))
        mesh.connect(fast, slow)
        try mesh.broadcast(Data("hi".utf8), from: fast)
        #expect(mesh.payloads(of: slow) == [Data("hi".utf8)])
    }

    @Test func aDeviceWhoseClockIsFarOffIsNotHeard() throws {
        var mesh = Simulation()
        let wrong = mesh.addDevice(clockOffset: .seconds(-3_600))
        let right = mesh.addDevice()
        mesh.connect(wrong, right)
        #expect(mesh.peers(of: right).isEmpty)
    }
}
