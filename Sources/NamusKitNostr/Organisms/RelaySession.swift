import Foundation
import NamusKitCore
import NamusKitRealtime
import Synchronization

/// What a relay keeps per socket, and what a ``Relay`` restores on each new one: its subscriptions, the events it
/// hasn't answered yet, and how far the socket's credentials have got.
///
/// The relay's actor and its ``RelaySocketSetup`` both read and change it, so it lives behind a lock rather than on
/// the actor, and holds no reference back to the relay.
///
/// It's the one owner of the socket generation: the number of the socket that carries the relay's traffic. That
/// changes only once a new socket's setup has ended and the socket takes the traffic over, in
/// ``takeOver(credentialPhase:)``. Until then, as during a network handover, the old socket carries the traffic, and
/// what it sends counts as its own: its refusals and verdicts settle nothing on the new socket, whose setup keeps the
/// new socket's credentials to itself until it takes over. Once the traffic has moved, the connection doesn't say
/// which socket a message came on, so what the old one still delivers as it drains counts as the new one's.
final class RelaySession: Sendable {
    /// How far a socket has got with the relay's challenge (NIP-42).
    enum CredentialPhase: Equatable {
        /// The relay hasn't sent a challenge on the socket.
        case notAsked
        /// Responses to the challenge are out, waiting for the relay's verdicts: the keys not answered yet, by the
        /// ID of their response, and those accepted so far.
        case answering(pending: [Event.ID: PublicKey], accepted: Set<PublicKey>)
        /// The relay has given its verdict on every response: the keys it accepted, perhaps none.
        case settled(accepted: Set<PublicKey>)

        /// Answering a challenge with responses for `pending`, no verdict in yet; settled, with no key accepted, when
        /// there are none.
        init(answering pending: [Event.ID: PublicKey]) {
            self = pending.isEmpty ? .settled(accepted: []) : .answering(pending: pending, accepted: [])
        }

        /// The keys the relay has accepted so far.
        var acceptedKeys: Set<PublicKey> {
            switch self {
            case .notAsked: []
            case .answering(_, let accepted), .settled(let accepted): accepted
            }
        }

        /// Ends the wait for the relay on the socket, and returns the phase it ended: keys still waiting for a
        /// verdict count as refused, and a socket never challenged has none accepted. Either way, a refusal for want
        /// of credentials is final from now on, until a new challenge starts answering again.
        mutating func settle() -> CredentialPhase {
            let ended = self
            self = .settled(accepted: ended.acceptedKeys)
            return ended
        }

        /// Takes the relay's verdict on the response with `id`, and returns the key it was for, or `nil` when it
        /// answered no response waiting on the socket.
        mutating func takeVerdict(on id: Event.ID, isAccepted: Bool) -> PublicKey? {
            guard case .answering(var pending, var accepted) = self, let key = pending.removeValue(forKey: id) else {
                return nil
            }
            if isAccepted {
                accepted.insert(key)
            }
            self = pending.isEmpty ? .settled(accepted: accepted) : .answering(pending: pending, accepted: accepted)
            return key
        }
    }

    struct State {
        /// The open subscriptions, restored on every new socket.
        var requests: [String: [Filter]] = [:]
        /// The order subscriptions were opened in, so they're restored in that order.
        var requestOrder: [String] = []
        /// The subscriptions the socket carrying the traffic has been sent, or has had queued for it, with the filters
        /// they went with: what its setup restored, then each REQ since.
        var sentRequests: [String: [Filter]] = [:]
        /// Events written and not answered yet, sent again on a new socket.
        var unanswered: [Event.ID: Event] = [:]
        /// The keys to present when the relay asks.
        var credentials: [PrivateKey] = []
        /// Counts the sockets that have taken the traffic over, so what belongs to an old one is told apart.
        var socket: UInt64 = 0
        /// How far the socket carrying the traffic has got with the relay's challenge.
        var credentialPhase = CredentialPhase.notAsked

        /// The keys the relay accepted on the socket carrying the traffic.
        var acceptedKeys: Set<PublicKey> {
            credentialPhase.acceptedKeys
        }
    }

    private let state = Mutex(State())

    /// Reads or changes the state under the lock.
    func withState<Result>(_ body: (inout State) -> Result) -> Result {
        state.withLock { body(&$0) }
    }

    /// What a new socket must be told.
    struct Restoration {
        /// The subscriptions, in the order they were opened.
        let requests: [ClientMessage]
        /// The events still unanswered.
        let unanswered: [Event]
    }

    /// Hands the relay's traffic to a new socket whose setup has ended, with `credentialPhase` as the setup left it,
    /// and returns what the socket must be told: the subscriptions and the unanswered events as they stand now, so
    /// nothing made while it was set up is missed. Its subscriptions then count as sent on it, and what belonged to
    /// the socket before it is told apart.
    func takeOver(credentialPhase: CredentialPhase) -> Restoration {
        state.withLock { state in
            state.socket += 1
            state.credentialPhase = credentialPhase
            state.sentRequests = state.requests
            let requests = state.requestOrder.compactMap { id in
                state.requests[id].map { ClientMessage.request(subscriptionID: id, filters: $0) }
            }
            return Restoration(requests: requests, unanswered: Array(state.unanswered.values))
        }
    }

    /// Adds a subscription to restore.
    func addRequest(_ id: String, filters: [Filter]) {
        state.withLock { state in
            if state.requests.updateValue(filters, forKey: id) == nil {
                state.requestOrder.append(id)
            }
        }
    }

    /// Removes a subscription, so it isn't restored; the current socket no longer has it either.
    func removeRequest(_ id: String) {
        state.withLock { state in
            state.sentRequests[id] = nil
            if state.requests.removeValue(forKey: id) != nil {
                state.requestOrder.removeAll { $0 == id }
            }
        }
    }

    /// Notes that the current socket is sent the subscription `id` with `filters`.
    func noteRequestSent(_ id: String, filters: [Filter]) {
        state.withLock { $0.sentRequests[id] = filters }
    }

    /// The subscriptions the current socket hasn't been sent as they stand, in the order they were opened: those made
    /// or changed after its setup took what it restores. They count as sent from now on.
    func takeUnsentRequests() -> [ClientMessage] {
        state.withLock { state in
            let unsent = state.requestOrder.compactMap { id -> ClientMessage? in
                guard let filters = state.requests[id], state.sentRequests[id] != filters else { return nil }
                return ClientMessage.request(subscriptionID: id, filters: filters)
            }
            state.sentRequests = state.requests
            return unsent
        }
    }
}

/// Runs on every new socket of a relay's connection: answers the relay's challenge if it comes at once (NIP-42), then
/// takes the traffic over from the session, restoring the relay's subscriptions and sending again the events it hasn't
/// answered.
///
/// It takes them over only as it ends, so what's made while it waits, as the old socket carries the traffic during a
/// network handover, is restored too; until then, it keeps the new socket's credentials to itself. A challenge that
/// comes later, once the socket is open, is answered by the ``Relay`` itself.
struct RelaySocketSetup: SocketAuthenticator {
    let session: RelaySession
    let relayURL: URL
    /// How long to wait for a challenge before going on without one; zero to not wait.
    let challengeTimeout: Duration
    /// How long to wait, in all, for the relay's verdicts on the credentials.
    let verdictTimeout: Duration
    /// The relay's stopwatch: the waits go through it, and their deadlines are its readings.
    let stopwatch: Stopwatch
    let now: @Sendable () -> Date
    /// Where the setup logs, under the relay's category, "nostr.relay".
    let log: Log

    /// Creates the setup a relay runs on each new socket.
    ///
    /// - Parameter log: Where the setup logs the challenge, the credentials and what it restores; it writes under
    ///   the relay's category, "nostr.relay".
    init(
        session: RelaySession,
        relayURL: URL,
        challengeTimeout: Duration,
        verdictTimeout: Duration,
        stopwatch: Stopwatch,
        now: @escaping @Sendable () -> Date,
        log: Log = .disabled
    ) {
        self.session = session
        self.relayURL = relayURL
        self.challengeTimeout = challengeTimeout
        self.verdictTimeout = verdictTimeout
        self.stopwatch = stopwatch
        self.now = now
        var log = log
        log.category = "nostr.relay"
        self.log = log
    }

    func authenticate(_ socket: PendingSocket) async throws {
        let credentials = session.withState { $0.credentials }
        var credentialPhase = RelaySession.CredentialPhase.notAsked
        if !credentials.isEmpty, challengeTimeout > .zero {
            if let first = try await receive(on: socket, until: stopwatch.elapsed + challengeTimeout) {
                if case .challenge(let challenge)? = try? RelayMessage(parsing: first.text ?? "") {
                    credentialPhase = try await respond(to: challenge, with: credentials, on: socket)
                } else {
                    log.debug("A new socket's first message wasn't a challenge: passing it on")
                    socket.forward(first)
                }
            } else {
                log.debug("No challenge came on a new socket within \(challengeTimeout): going on without one")
            }
        }
        // A setup the connection has given up on takes nothing over: its socket never carries the traffic.
        try Task.checkCancellation()
        let restoration = session.takeOver(credentialPhase: credentialPhase)
        for request in restoration.requests {
            try await socket.send(.text(request.encoded()))
        }
        for event in restoration.unanswered {
            try await socket.send(.text(ClientMessage.event(event).encoded()))
        }
        if !restoration.requests.isEmpty || !restoration.unanswered.isEmpty {
            log.debug("""
                Restored \(restoration.requests.count) subscription(s) and sent \(restoration.unanswered.count) \
                unanswered event(s) again on a new socket
                """)
        }
    }

    /// Sends one response for each key, and waits at most ``verdictTimeout`` in all for the relay's verdicts,
    /// passing on whatever else it sends meanwhile, and returns the phase they leave the socket in: keys it gives no
    /// verdict on in time count as refused, so it's always settled.
    private func respond(
        to challenge: String,
        with credentials: [PrivateKey],
        on socket: PendingSocket
    ) async throws -> RelaySession.CredentialPhase {
        var pending: [Event.ID: PublicKey] = [:]
        var responses: [Event] = []
        for key in credentials {
            let response = try Relay.challengeResponse(to: challenge, relayURL: relayURL, key: key, at: now())
            pending[response.id] = key.publicKey
            responses.append(response)
        }
        var phase = RelaySession.CredentialPhase(answering: pending)
        log.info("Presenting \(responses.count) credentials to \(redacted: relayURL.absoluteString) on a new socket")
        for response in responses {
            try await socket.send(.text(ClientMessage.challengeResponse(response).encoded()))
        }
        let deadline = stopwatch.elapsed + verdictTimeout
        while case .answering = phase {
            guard stopwatch.elapsed < deadline, let message = try await receive(on: socket, until: deadline) else {
                break
            }
            if case .eventResult(let id, let isAccepted, let reason)? = try? RelayMessage(parsing: message.text ?? ""),
               let key = phase.takeVerdict(on: id, isAccepted: isAccepted) {
                let relay = relayURL.absoluteString
                if isAccepted {
                    log.info("\(redacted: relay) accepted \(redacted: key.hexEncodedString())")
                } else {
                    log.error("\(redacted: relay) refused a credential: \(public: reason)")
                }
            } else {
                socket.forward(message)
            }
        }
        if case .answering(let unanswered, _) = phase {
            log.warning("\(redacted: relayURL.absoluteString) gave no verdict on \(unanswered.count) credentials")
        }
        _ = phase.settle()
        return phase
    }

    /// The next message on `socket`, or `nil` when none comes before the stopwatch reads `deadline`. A message that
    /// comes just as the time runs out is still returned, never lost.
    private func receive(
        on socket: PendingSocket,
        until deadline: Duration
    ) async throws(RealtimeError) -> SocketMessage? {
        enum Outcome: Sendable {
            case message(SocketMessage)
            case failure(RealtimeError)
            case timeUp
        }
        let outcome = await withTaskGroup(of: Outcome.self) { group in
            group.addTask {
                do throws(RealtimeError) {
                    return .message(try await socket.receive())
                } catch {
                    return .failure(error)
                }
            }
            group.addTask { [stopwatch] in
                try? await stopwatch.sleep(until: deadline)
                return .timeUp
            }
            var outcome = await group.next() ?? .timeUp
            group.cancelAll()
            // The other task, cancelled: a receive that had already got a message returns it anyway.
            while let other = await group.next() {
                if case .message = other {
                    outcome = other
                }
            }
            return outcome
        }
        switch outcome {
        case .message(let message): return message
        case .failure(let error): throw error
        case .timeUp: return nil
        }
    }
}

extension SocketMessage {
    /// The message as text: a text message's text, or a binary message's bytes when they're UTF-8.
    var text: String? {
        switch self {
        case .text(let text): text
        case .binary(let data): String(validating: data, as: UTF8.self)
        }
    }
}
