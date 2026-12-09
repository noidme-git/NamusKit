import Foundation
import NamusKitCore
import NamusKitIdentity

/// A mesh of nearby devices: each finds the others over a short-range radio, announces who it is, and relays packets
/// for the rest, so a message reaches devices out of range of its sender.
///
/// A mesh runs over a ``Radio``: ``BluetoothRadio`` on devices, ``InMemoryRadio`` in tests. It signs everything it
/// sends with the app's `Identity` from NamusKitIdentity, so every ``Peer`` and every ``Message`` comes with an
/// identity that's been checked.
///
/// ```swift
/// let radio = BluetoothRadio(serviceID: serviceID, characteristicID: characteristicID)
/// let mesh = Mesh(radio: radio, identity: identity, announcement: Data("Sam".utf8))
/// await mesh.start()
///
/// Task {
///     for await message in mesh.messages() {
///         show(message.payload, from: message.sender)
///     }
/// }
/// try await mesh.broadcast(Data("Hello, everyone nearby".utf8))
/// ```
///
/// - **Peers.** Each device announces its public identity, with a little data of the app's, such as a name, when a
///   link opens and every ``Policy/announceInterval``. Announces are signed, and bind the device's short-lived peer
///   ID, which changes every ``Policy/peerIDLifetime``, to its identity. Peers come and go in ``stateUpdates()``.
/// - **Relaying.** Every packet carries a hop limit and a random ID. Devices relay what they haven't seen, after a
///   random delay, until the hop limit runs out, leaving out the neighbours they heard a copy from; in a dense mesh
///   each relays a broadcast only by chance. A packet for one peer goes straight to it when it's a neighbour.
/// - **Fragments.** A packet longer than a link's datagrams is split into fragments for that link, and joined again
///   by the device at its other end. Fragments that stop coming are dropped after ``Policy/fragmentTimeout``.
/// - **Write queues.** Each link has a queue the radio writes from as fast as it takes datagrams. Announces go first,
///   then this device's messages, then what it relays; a full queue drops relays first.
///
/// The mesh doesn't keep messages for peers that are out of reach: it sends only to devices it reaches now. Pair it
/// with an outbox that sends again later for that. It doesn't encrypt either: seal a private payload to its recipient
/// before sending it.
public actor Mesh {
    /// The longest announcement, in bytes. Announces go to every device in reach, so keep them short.
    public static let maximumAnnouncementLength = 512

    private let radio: any Radio
    private var node: Node
    private let stopwatch: Stopwatch
    private let now: @Sendable () -> Date
    private let log: Log

    private var availability = Availability.unknown
    /// Counts starts and stops, so a start still waiting on the radio gives way to a stop or start after it.
    private var generation = 0
    private var radioTask: Task<Void, Never>?
    private var timerTask: Task<Void, Never>?
    private var armedDeadline: Duration?
    private var writers: [LinkID: Writer] = [:]
    private var writerTokens: UInt64 = 0
    private let stateFanOut: FanOut<State>
    private let messageFanOut: FanOut<Message>

    /// Creates a mesh. It does nothing until ``start()``.
    ///
    /// - Parameters:
    ///   - radio: The radio that finds nearby devices and carries datagrams to them.
    ///   - identity: Who this device is. Everything it sends is signed with this identity's signing key.
    ///   - announcement: What this device tells every device in reach about itself, such as a display name, at most
    ///     ``maximumAnnouncementLength`` bytes. Peers see it in ``Peer/announcement``.
    ///   - policy: How the mesh announces, relays and bounds what it holds.
    ///   - clock: The clock that times announces, relays and timeouts.
    ///   - now: The date stamped on packets, which other devices compare with their own clocks.
    ///   - log: Where the mesh writes what happens, under the category "mesh", with peers, links and peer IDs
    ///     redacted, and never a payload or an announcement.
    ///
    /// - Precondition: `announcement` is at most ``maximumAnnouncementLength`` bytes. A longer one is a programmer
    ///   error, as it is for ``setAnnouncement(_:)``, which throws instead for announcements made at run time.
    public init(
        radio: some Radio,
        identity: Identity,
        announcement: Data = Data(),
        policy: Policy = .standard,
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.init(
            radio: radio,
            identity: identity,
            announcement: announcement,
            policy: policy,
            clock: clock,
            now: now,
            random: SystemRandomNumberGenerator(),
            log: log
        )
    }

    /// Creates a mesh whose random numbers come from `random`, such as a seeded generator in tests.
    init(
        radio: some Radio,
        identity: Identity,
        announcement: Data,
        policy: Policy,
        clock: some Clock<Duration>,
        now: @escaping @Sendable () -> Date,
        random: some RandomNumberGenerator & Sendable,
        log: Log
    ) {
        precondition(
            announcement.count <= Self.maximumAnnouncementLength,
            "An announcement is at most \(Self.maximumAnnouncementLength) bytes."
        )
        var log = log
        log.category = "mesh"
        self.radio = radio
        self.log = log
        self.now = now
        stopwatch = Stopwatch(clock)
        node = Node(identity: identity, announcement: announcement, policy: policy, random: random, log: log)
        stateFanOut = FanOut(
            bufferingNewest: 1,
            latest: State(availability: .unknown, isRunning: false, peers: [])
        )
        messageFanOut = FanOut(bufferingNewest: 1_024)
    }

    /// Ends every stream, and stops the radio if the mesh is still running, so it doesn't go on scanning and
    /// advertising for a mesh that's gone.
    deinit {
        radioTask?.cancel()
        timerTask?.cancel()
        for writer in writers.values {
            writer.task.cancel()
        }
        if node.isRunning {
            let radio = radio
            Task { await radio.stop() }
        }
        stateFanOut.finish()
        messageFanOut.finish()
    }

    // MARK: Running

    /// Starts the radio, so the mesh finds nearby devices and they find it. Does nothing while it's running.
    ///
    /// On iOS, starting the Bluetooth radio the first time asks the person for permission.
    public func start() async {
        guard !node.isRunning else {
            log.debug("Asked to start while running: nothing to do")
            return
        }
        generation += 1
        let current = generation
        node.start(at: moment)
        log.info("Started")
        publishState()
        let events = await radio.start()
        guard generation == current else {
            log.debug("A start gave way to a stop or start that came while the radio started")
            return
        }
        radioTask?.cancel()
        radioTask = Task { [weak self] in
            for await event in events {
                guard let self else { return }
                await self.handle(event)
            }
        }
        flush()
    }

    /// Stops the radio and forgets every link, peer and packet in flight. Messages sent and not yet written are lost.
    ///
    /// Call it when the app is done with the mesh. A mesh released while running also stops its radio, but only after
    /// it has gone, from a task of its own.
    public func stop() async {
        guard node.isRunning else {
            log.debug("Asked to stop while stopped: nothing to do")
            return
        }
        generation += 1
        node.stop()
        radioTask?.cancel()
        radioTask = nil
        timerTask?.cancel()
        timerTask = nil
        armedDeadline = nil
        for writer in writers.values {
            writer.task.cancel()
        }
        writers.removeAll()
        _ = node.takeOutputs()
        log.info("Stopped")
        publishState()
        await radio.stop()
    }

    // MARK: Sending

    /// Sends `payload` to every device the mesh reaches.
    ///
    /// Returning means the message is queued on at least one link, not that it arrived. A broadcast isn't
    /// acknowledged: in a dense mesh devices relay it by chance, so a device can miss it.
    ///
    /// - Throws: ``MeshError/notRunning``, ``MeshError/notConnected`` when no device is linked,
    ///   ``MeshError/payloadTooLarge(length:maximum:)`` beyond the policy's ``Policy/maximumMessageLength``, and
    ///   ``MeshError/congested`` when every link's queue is full.
    public func broadcast(_ payload: Data) throws(MeshError) {
        defer { flush() }
        try node.send(payload, to: nil, at: moment)
    }

    /// Sends `payload` to one peer, by the fingerprint of its identity.
    ///
    /// Devices on the way relay it without a chance of skipping, and only over the link to the peer once one is its
    /// neighbour. Returning means the message is queued, not that it arrived: acknowledge it in the app's own
    /// protocol when that matters.
    ///
    /// - Throws: ``MeshError/peerUnreachable`` when the peer isn't among ``State/peers``, and the errors
    ///   ``broadcast(_:)`` throws.
    public func send(_ payload: Data, to peer: Fingerprint) throws(MeshError) {
        defer { flush() }
        try node.send(payload, to: peer, at: moment)
    }

    /// Replaces what this device announces about itself, and announces it at once to every device in reach.
    ///
    /// - Throws: ``MeshError/payloadTooLarge(length:maximum:)`` when it's longer than
    ///   ``maximumAnnouncementLength``.
    public func setAnnouncement(_ announcement: Data) throws(MeshError) {
        defer { flush() }
        try node.setAnnouncement(announcement, at: moment)
    }

    // MARK: Observing

    /// What the mesh is doing now.
    public nonisolated var state: State {
        stateFanOut.latest ?? State(availability: .unknown, isRunning: false, peers: [])
    }

    /// The mesh's state now and after every change: whether the radio can be used, whether the mesh is running, and
    /// the peers it reaches.
    ///
    /// Each call returns a new stream that starts with the state now. A reader that falls behind gets the latest
    /// state, not every one in between. The stream ends when the mesh goes away.
    public nonisolated func stateUpdates() -> AsyncStream<State> {
        stateFanOut.makeStream()
    }

    /// The messages that arrive for this device from now on: broadcasts, and messages sent to it.
    ///
    /// Each call returns a new stream, and each stream gets every message. A reader that falls more than 1,024
    /// messages behind loses the oldest. The stream ends when the mesh goes away.
    public nonisolated func messages() -> AsyncStream<Message> {
        messageFanOut.makeStream()
    }

}

// The mesh's machinery: radio events in, writers out, one timer, and the state its observers see.
extension Mesh {
    // MARK: Radio

    private func handle(_ event: RadioEvent) {
        guard node.isRunning else { return }
        switch event {
        case .availabilityChanged(let availability):
            self.availability = availability
            log.notice("Radio is \(public: String(describing: availability))")
            if availability != .available {
                node.closeAllLinks(at: moment)
            }
            publishState()
        case .linkOpened(let link, let maximumDatagramLength):
            node.openLink(link, maximumDatagramLength: maximumDatagramLength, at: moment)
        case .linkClosed(let link):
            node.closeLink(link, at: moment)
            if let writer = writers.removeValue(forKey: link) {
                log.debug("Stopped writing to \(redacted: link)")
                writer.task.cancel()
            }
        case .received(let datagram, let link):
            node.receive(datagram, over: link, at: moment)
        }
        flush()
    }

    // MARK: Writing

    /// A task writing one link's queue, and the token that tells it from a later writer for the same link.
    private struct Writer {
        let token: UInt64
        let task: Task<Void, Never>
    }

    /// Hands on what the node has done, and sets the timer for what it does next.
    private func flush() {
        let outputs = node.takeOutputs()
        for link in outputs.readyLinks {
            startWriter(for: link)
        }
        for message in outputs.messages {
            messageFanOut.yield(message)
        }
        if outputs.peersChanged {
            publishState()
        }
        armTimer()
    }

    /// Starts writing `link`'s queue, unless a writer is at it.
    private func startWriter(for link: LinkID) {
        guard writers[link] == nil else { return }
        writerTokens += 1
        let token = writerTokens
        let task = Task<Void, Never> { [weak self] in
            await self?.write(link, token: token)
        }
        writers[link] = Writer(token: token, task: task)
    }

    /// Writes `link`'s queue one datagram at a time, each once the radio has taken the last, until it's empty.
    private func write(_ link: LinkID, token: UInt64) async {
        while !Task.isCancelled, let datagram = node.nextDatagram(for: link) {
            do {
                try await radio.send(datagram, over: link)
            } catch {
                log.warning("A write to \(redacted: link) failed: \(error)")
                break
            }
        }
        if writers[link]?.token == token {
            writers[link] = nil
        }
    }

    // MARK: Time

    private var moment: Moment {
        Moment(elapsed: stopwatch.elapsed, date: now())
    }

    /// Sets one timer for the node's next deadline.
    private func armTimer() {
        guard let deadline = node.nextDeadline else {
            timerTask?.cancel()
            timerTask = nil
            armedDeadline = nil
            return
        }
        guard deadline != armedDeadline || timerTask == nil else { return }
        timerTask?.cancel()
        armedDeadline = deadline
        let stopwatch = stopwatch
        timerTask = Task { [weak self] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            await self?.timerFired(for: deadline)
        }
    }

    private func timerFired(for deadline: Duration) {
        guard armedDeadline == deadline else { return }
        timerTask = nil
        armedDeadline = nil
        node.advance(to: moment)
        flush()
    }

    // MARK: State

    /// Hands the state on when it changed. Only the mesh's actor publishes, so the check and the hand-off can't
    /// interleave with another.
    private func publishState() {
        let state = State(availability: availability, isRunning: node.isRunning, peers: node.peers)
        guard state != stateFanOut.latest else { return }
        log.debug("""
            Now \(public: state.isRunning ? "running" : "stopped"), radio \
            \(public: String(describing: state.availability)), \(state.peers.count) peer(s) in reach
            """)
        stateFanOut.yield(state)
    }
}
