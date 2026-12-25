import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitModeration
import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting

/// Invented, neutral sample data around one fixed moment: an operator, a person who isn't one, and the things they
/// label.
enum Samples {
    /// The operator's key, which the app pins.
    static let operatorKey = PrivateKey(testSeed: "operator")
    /// A key no app pins: a stranger's.
    static let stranger = PrivateKey(testSeed: "stranger")
    /// A person whose things are labelled.
    static let seller = PrivateKey(testSeed: "seller")

    /// The moment the samples are set around: 15 January 2027, 08:00 UTC.
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    /// The relay every sample pool holds.
    static let relayURL = URL(string: "wss://relay.example.com")!
    /// A second relay, for a pool of two.
    static let otherRelayURL = URL(string: "wss://relay-two.example.com")!
    /// The namespace the operator's labels are in.
    static let namespace = "example.moderation"

    /// The seller's bicycle, as an address: an item.
    static let bicycle = address("bicycle")

    /// The seller's lamp, as another address: an item.
    static let lamp = address("lamp")

    /// The address of the seller's listing `identifier`.
    static func address(_ identifier: String) -> Event.Address {
        guard let address = Event.Address(kind: 30402, author: seller.publicKey, identifier: identifier) else {
            preconditionFailure("A listing's address takes the identifier \(identifier)")
        }
        return address
    }

    /// The text identifier of `address`, as its `a` tag writes it.
    static func contentID(_ address: Event.Address) -> ContentID {
        ContentID.sample(address.tagValue)
    }

    /// The text identifier of the event `id`, in lowercase hex.
    static func contentID(_ id: Event.ID) -> ContentID {
        ContentID.sample(id.hexEncodedString())
    }
}

extension RawRepresentable where RawValue == String {
    /// The value whose text is `text`, for samples whose text is known to pass the type's check.
    static func sample(_ text: String) -> Self {
        guard let value = Self(rawValue: text) else {
            preconditionFailure("\(Self.self) refuses the sample text \(text)")
        }
        return value
    }
}

/// How a harness's relays and their pool take what the relays answer.
enum PoolSetup: Sendable {
    /// Each relay sends every event at once, with no write budget, and the pool keeps no health, so a relay the test
    /// has refuse an event, even as too many, takes the next one: what the kit does with each answer, alone.
    case isolated

    /// As an app gets them by default: each relay paces its writes as standard, and the pool keeps its relays' health
    /// under the standard policy, so a relay that fails rests, and one that refuses has its writes paused.
    case standard
}

/// A pool of relays that scripted servers play, one each, on clocks the test moves: the test plays the relays.
struct RelayHarness {
    let clock = ManualClock(startDate: Samples.now)
    /// The clock the pool keeps its relays' health on: a rest or a pause ends as the test moves it.
    let poolClock: ManualClock
    /// The clock the relays pace and time their writes on: a hold on writes after a refusal as too many ends as the
    /// test moves it.
    let relayClock: ManualClock
    /// The pool's relays, in its order, each with the server that plays it.
    let relays: [(server: ScriptedServer, relay: Relay)]
    let pool: RelayPool

    /// A pool of the relays at `urls`: the sample relay alone by default.
    ///
    /// - Parameters:
    ///   - urls: The pool's relays, in its order.
    ///   - configuration: How the pool merges subscriptions; the pool's defaults unless a test sets its own.
    ///   - setup: How the relays and the pool take what the relays answer: isolated by default.
    init(
        urls: [URL] = [Samples.relayURL],
        configuration: RelayPool.Configuration = RelayPool.Configuration(),
        setup: PoolSetup = .isolated
    ) {
        let poolClock = ManualClock()
        let relayClock = ManualClock()
        relays = urls.map { url in
            let server = ScriptedServer()
            let relay = Relay(
                url: url,
                connector: server,
                networkMonitor: nil,
                configuration: Relay.Configuration(connection: WebSocketConnection.Configuration(pingInterval: nil)),
                pacing: setup == .standard ? Relay.Pacing() : nil,
                clock: relayClock,
                now: { Samples.now }
            )
            return (server, relay)
        }
        pool = RelayPool(
            relays: relays.map(\.relay),
            configuration: configuration,
            health: setup == .standard ? RelayHealthPolicy() : nil,
            clock: poolClock
        )
        self.poolClock = poolClock
        self.relayClock = relayClock
    }

    /// Starts the pool, and gives the first relay's socket once every relay is open.
    func open() async throws -> ScriptedSocket {
        try await openEach()[0]
    }

    /// Starts the pool, and gives each relay's socket, in the pool's order, once every relay is open.
    func openEach() async throws -> [ScriptedSocket] {
        await pool.start()
        var sockets: [ScriptedSocket] = []
        for (server, relay) in relays {
            let socket = try await server.nextSocket()
            socket.accept()
            for await state in relay.stateUpdates() where state == .open {
                break
            }
            sockets.append(socket)
        }
        return sockets
    }

    /// The next subscription the relay is asked for, past any other message.
    func nextRequest(on socket: ScriptedSocket) async throws -> (id: String, filters: [Filter]) {
        while true {
            guard case .text(let text) = try await socket.nextSentMessage() else { continue }
            if case .request(let id, let filters) = try ClientMessage(parsing: text) {
                return (id, filters)
            }
        }
    }

    /// The ID of the next subscription the relay is asked to close, past any other message.
    func nextClose(on socket: ScriptedSocket) async throws -> String {
        while true {
            guard case .text(let text) = try await socket.nextSentMessage() else { continue }
            if case .close(let id) = try ClientMessage(parsing: text) {
                return id
            }
        }
    }
}

extension ScriptedSocket {
    /// Sends a message to the client, as the relay.
    func deliver(_ message: RelayMessage) {
        deliver(.text(message.encoded()))
    }

    /// Sends `events` for the subscription `id`, then the end of its stored events, as the relay.
    func answer(_ id: String, with events: [Event]) {
        for event in events {
            deliver(.event(subscriptionID: id, event))
        }
        deliver(.endOfStoredEvents(subscriptionID: id))
    }

    /// Sends `event` for the subscription `id` with its signature broken, as a relay that forged or damaged it.
    func deliverForged(_ event: Event, for id: String) {
        var text = RelayMessage.event(subscriptionID: id, event).encoded()
        guard let range = text.range(of: #""sig":""#) else {
            preconditionFailure("An encoded event has a signature")
        }
        let first = text.index(range.upperBound, offsetBy: 0)
        text.replaceSubrange(first...first, with: text[first] == "0" ? "1" : "0")
        deliver(.text(text))
    }
}
