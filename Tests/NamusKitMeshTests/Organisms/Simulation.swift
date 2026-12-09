import Foundation
import NamusKitIdentity
@testable import NamusKitMesh
import NamusKitTesting
import Testing

/// Several mesh nodes on one timeline, joined by links the test lays out, with every datagram delivered at once and
/// in order unless the test loses it.
///
/// It drives ``Node`` directly, the logic ``Mesh`` runs, so scenarios are synchronous and repeat exactly: time moves
/// only in ``advance(by:)``, and each node's random numbers come from its own seed, counted on from `firstSeed`.
struct Simulation {
    struct Device {
        var node: Node
        let identity: Identity
        /// How far this device's date is from the simulation's, as when its clock is set wrong.
        var clockOffset: Duration
        /// The messages it has delivered, in order.
        var messages: [Mesh.Message] = []
        /// How many times its peers have changed.
        var peerChanges = 0
    }

    struct Connection {
        let first: Int
        let firstLink: Mesh.LinkID
        let second: Int
        let secondLink: Mesh.LinkID
        var isOpen = true
    }

    private(set) var devices: [Device] = []
    private(set) var connections: [Connection] = []
    private(set) var elapsed: Duration = .zero
    /// Every datagram written on any link, lost or not.
    private(set) var datagramCount = 0
    /// Decides whether a datagram written by one device to another is lost.
    var isLost: (_ from: Int, _ to: Int, _ datagram: Data) -> Bool = { _, _, _ in false }
    private var nextSeed: UInt64

    /// An empty simulation whose devices take seeds from `firstSeed` on.
    init(firstSeed: UInt64 = 1) {
        nextSeed = firstSeed
    }

    // MARK: Layout

    /// Adds a started device; returns its index.
    @discardableResult
    mutating func addDevice(
        policy: Mesh.Policy = .standard,
        announcement: Data = Data(),
        identity: Identity = Identity(),
        clockOffset: Duration = .zero
    ) -> Int {
        var node = Node(
            identity: identity,
            announcement: announcement,
            policy: policy,
            random: SeededRandomNumberGenerator(seed: nextSeed),
            log: .disabled
        )
        nextSeed += 1
        let index = devices.count
        devices.append(Device(node: node, identity: identity, clockOffset: clockOffset))
        node.start(at: moment(for: index))
        devices[index].node = node
        return index
    }

    /// Adds `count` devices with one policy; returns their indices.
    mutating func addDevices(_ count: Int, policy: Mesh.Policy = .standard) -> [Int] {
        (0 ..< count).map { _ in addDevice(policy: policy) }
    }

    /// Opens a link between two devices and lets their announces cross it; returns the connection's index.
    @discardableResult
    mutating func connect(_ first: Int, _ second: Int, maximumDatagramLength: Int = 512) -> Int {
        let connection = Connection(first: first, firstLink: .random(), second: second, secondLink: .random())
        connections.append(connection)
        let length = maximumDatagramLength
        devices[first].node.openLink(connection.firstLink, maximumDatagramLength: length, at: moment(for: first))
        devices[second].node.openLink(connection.secondLink, maximumDatagramLength: length, at: moment(for: second))
        collectOutputs()
        settle()
        return connections.count - 1
    }

    /// Links each device to the next.
    mutating func connectChain(_ indices: [Int], maximumDatagramLength: Int = 512) {
        for (first, second) in zip(indices, indices.dropFirst()) {
            connect(first, second, maximumDatagramLength: maximumDatagramLength)
        }
    }

    /// Sets how far a device's date is from the simulation's, as when its clock is corrected.
    mutating func setClockOffset(_ offset: Duration, of index: Int) {
        devices[index].clockOffset = offset
    }

    /// Closes a connection on both sides.
    mutating func disconnect(_ index: Int) {
        guard connections[index].isOpen else { return }
        connections[index].isOpen = false
        let connection = connections[index]
        devices[connection.first].node.closeLink(connection.firstLink, at: moment(for: connection.first))
        devices[connection.second].node.closeLink(connection.secondLink, at: moment(for: connection.second))
        collectOutputs()
    }

    // MARK: Traffic

    /// Broadcasts from a device and lets the datagrams already queued arrive; relays wait for ``advance(by:)``.
    mutating func broadcast(_ payload: Data, from index: Int) throws(MeshError) {
        try devices[index].node.send(payload, to: nil, at: moment(for: index))
        settle()
    }

    /// Sends from one device to another, by its fingerprint.
    mutating func send(_ payload: Data, from index: Int, to recipient: Int) throws(MeshError) {
        try devices[index].node.send(payload, to: devices[recipient].identity.fingerprint, at: moment(for: index))
        settle()
    }

    /// Hands a datagram to a device as if the other end of a connection wrote it, as one that forges packets would,
    /// and lets what it sends in answer arrive.
    mutating func inject(_ datagram: Data, into index: Int, over connection: Int) {
        let link = connections[connection]
        let receiverLink = link.first == index ? link.firstLink : link.secondLink
        devices[index].node.receive(datagram, over: receiverLink, at: moment(for: index))
        collectOutputs(of: index)
        settle()
    }

    /// Writes every queued datagram to the other end of its link until no link has anything left.
    mutating func settle() {
        var moved = true
        var rounds = 0
        while moved {
            moved = false
            rounds += 1
            guard rounds < 100_000 else {
                Issue.record("The simulation didn't settle")
                return
            }
            for connection in connections where connection.isOpen {
                let one = (device: connection.first, link: connection.firstLink)
                let other = (device: connection.second, link: connection.secondLink)
                let forth = deliver(from: one, to: other)
                let back = deliver(from: other, to: one)
                moved = moved || forth || back
            }
        }
    }

    /// Writes what one end of a link has queued to the other end; returns whether anything moved.
    private mutating func deliver(
        from sender: (device: Int, link: Mesh.LinkID),
        to receiver: (device: Int, link: Mesh.LinkID)
    ) -> Bool {
        var moved = false
        while let datagram = devices[sender.device].node.nextDatagram(for: sender.link) {
            moved = true
            datagramCount += 1
            guard !isLost(sender.device, receiver.device, datagram) else { continue }
            devices[receiver.device].node.receive(datagram, over: receiver.link, at: moment(for: receiver.device))
            collectOutputs(of: receiver.device)
        }
        return moved
    }

    // MARK: Time

    /// Moves time on by `duration`, doing what every device has due on the way, in order, and settling after each.
    mutating func advance(by duration: Duration) {
        let end = elapsed + duration
        var steps = 0
        while let next = devices.compactMap(\.node.nextDeadline).min(), next <= end {
            steps += 1
            guard steps < 1_000_000 else {
                Issue.record("A deadline didn't move on")
                return
            }
            elapsed = max(elapsed, next)
            for index in devices.indices where (devices[index].node.nextDeadline ?? .seconds(Int64.max)) <= elapsed {
                devices[index].node.advance(to: moment(for: index))
                collectOutputs(of: index)
            }
            settle()
        }
        elapsed = end
    }

    /// The moment as a device sees it.
    func moment(for index: Int) -> Moment {
        let offset = devices.indices.contains(index) ? devices[index].clockOffset : .zero
        let seconds = (elapsed + offset) / .seconds(1)
        return Moment(elapsed: elapsed, date: testStartDate.addingTimeInterval(seconds))
    }

    // MARK: Reading

    /// The peers a device knows.
    func peers(of index: Int) -> [Mesh.Peer] {
        devices[index].node.peers
    }

    /// The peer a device knows as another device, if it knows it.
    func peer(of index: Int, for other: Int) -> Mesh.Peer? {
        peers(of: index).first { $0.id == devices[other].identity.fingerprint }
    }

    /// The messages a device has delivered.
    func messages(of index: Int) -> [Mesh.Message] {
        devices[index].messages
    }

    /// The payloads a device has delivered.
    func payloads(of index: Int) -> [Data] {
        devices[index].messages.map(\.payload)
    }

    private mutating func collectOutputs() {
        for index in devices.indices {
            collectOutputs(of: index)
        }
    }

    private mutating func collectOutputs(of index: Int) {
        let outputs = devices[index].node.takeOutputs()
        devices[index].messages += outputs.messages
        if outputs.peersChanged {
            devices[index].peerChanges += 1
        }
    }
}
