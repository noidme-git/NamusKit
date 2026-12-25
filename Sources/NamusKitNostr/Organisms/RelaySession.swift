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
/// changes in ``takeOver(credentialPhase:)``, once a new socket's setup is done with the relay's challenge and before
/// it writes what it restores. Until then, as during a network handover, the old socket carries the traffic, and what
/// it sends counts as its own: its refusals and verdicts settle nothing on the new socket, whose setup keeps the new
/// socket's credentials to itself until it takes over.
///
/// The connection says neither when a handover's socket takes the traffic over nor which socket a message came on, so
/// the old socket's traffic counts as the new one's in two windows: what the relay writes from the take-over until the
/// connection moves the traffic goes only to the old socket, and what the old socket delivers as it drains after that
/// is judged by the new socket's credentials. A setup whose writes fail leaves the generation on a socket that never
/// carried the traffic.
final class RelaySession: Sendable {
    /// How far a socket has got with the relay's challenge (NIP-42).
    enum CredentialPhase: Equatable {
        /// The relay hasn't sent a challenge on the socket.
        case notAsked
        /// Logins to the challenge are under way: the keys whose login is still being signed, the keys whose login is
        /// out waiting for the relay's verdict, by the login's ID, and those accepted so far.
        case answering(signing: Set<PublicKey>, pending: [Event.ID: PublicKey], accepted: Set<PublicKey>)
        /// The relay has given its verdict on every login, or none is to come: the keys it accepted, perhaps none.
        case settled(accepted: Set<PublicKey>)

        /// Answering a challenge with a login for each of `keys`, none signed yet; settled, with no key accepted, when
        /// there are none.
        init(signing keys: some Sequence<PublicKey>) {
            self = Self.answering(signing: Set(keys), pending: [:], accepted: []).settledOnceDone
        }

        /// The keys the relay has accepted so far.
        var acceptedKeys: Set<PublicKey> {
            switch self {
            case .notAsked: []
            case .answering(_, _, let accepted), .settled(let accepted): accepted
            }
        }

        /// The phase, settled when it's answering with no login left to sign or to have a verdict on.
        private var settledOnceDone: CredentialPhase {
            guard case .answering(let signing, let pending, let accepted) = self, signing.isEmpty, pending.isEmpty
            else { return self }
            return .settled(accepted: accepted)
        }

        /// Ends the wait for the relay on the socket, and returns the phase it ended: keys whose login isn't signed or
        /// has no verdict yet count as refused, and a socket never challenged has none accepted. Either way, a refusal
        /// for want of credentials is final from now on, until a new challenge starts answering again.
        mutating func settle() -> CredentialPhase {
            let ended = self
            self = .settled(accepted: ended.acceptedKeys)
            return ended
        }

        /// Takes what came of the login of `key`, which was being signed: out as the login with ID `id`, waiting for
        /// the relay's verdict, or, with no ID, unsigned, so the key counts as refused. Returns whether the key's login
        /// was being signed on the socket.
        mutating func takeLogin(of key: PublicKey, id: Event.ID?) -> Bool {
            guard case .answering(var signing, var pending, let accepted) = self, signing.remove(key) != nil else {
                return false
            }
            if let id {
                pending[id] = key
            }
            self = Self.answering(signing: signing, pending: pending, accepted: accepted).settledOnceDone
            return true
        }

        /// Takes the relay's verdict on the login with `id`, and returns the key it was for, or `nil` when it answered
        /// no login waiting on the socket.
        mutating func takeVerdict(on id: Event.ID, isAccepted: Bool) -> PublicKey? {
            guard case .answering(let signing, var pending, var accepted) = self,
                  let key = pending.removeValue(forKey: id) else {
                return nil
            }
            if isAccepted {
                accepted.insert(key)
            }
            self = Self.answering(signing: signing, pending: pending, accepted: accepted).settledOnceDone
            return key
        }
    }

    /// The open socket's login to its relay's last challenge: the task signing it, told apart from the logins before
    /// it by its token.
    struct Login {
        let token: UInt64
        let task: Task<Void, Never>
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
        /// The keys to present when the relay asks, at most as many as one socket takes, each once.
        var credentials: [RelayCredential] = []
        /// Counts the sockets that have taken the traffic over, so what belongs to an old one is told apart.
        var socket: UInt64 = 0
        /// How far the socket carrying the traffic has got with the relay's challenge.
        var credentialPhase = CredentialPhase.notAsked
        /// The login the socket carrying the traffic is signing, for its last challenge.
        var login: Login?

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

    /// Hands the relay's traffic to a new socket whose setup is done with the relay's challenge, with
    /// `credentialPhase` as the setup left it, and returns what the setup must write on the socket next: the
    /// subscriptions and the unanswered events as they stand now, so nothing made while it was set up is missed. Its
    /// subscriptions then count as sent on it, and what belonged to the socket before it is told apart: the login that
    /// socket was signing ends, and what it signs late is dropped.
    func takeOver(credentialPhase: CredentialPhase) -> Restoration {
        let (restoration, login) = state.withLock { state in
            state.socket += 1
            state.credentialPhase = credentialPhase
            state.sentRequests = state.requests
            let requests = state.requestOrder.compactMap { id in
                state.requests[id].map { ClientMessage.request(subscriptionID: id, filters: $0) }
            }
            defer { state.login = nil }
            return (Restoration(requests: requests, unanswered: Array(state.unanswered.values)), state.login)
        }
        login?.task.cancel()
        return restoration
    }

    /// Starts `login` as the one the socket carrying the traffic signs, in place of any before it, which ends, and
    /// returns the socket it's for. Its phase is answering, with each of `keys` signing.
    func startLogin(_ login: Login, signing keys: some Sequence<PublicKey>) -> UInt64 {
        let (socket, replaced) = state.withLock { state in
            state.credentialPhase = CredentialPhase(signing: keys)
            defer { state.login = login }
            return (state.socket, state.login)
        }
        replaced?.task.cancel()
        return socket
    }

    /// Ends the login the socket carrying the traffic is signing, if any, as when a new socket is challenged: the
    /// login's signers are cancelled, and what they sign late is dropped. The socket's phase stays as it was, so what
    /// it holds for its verdicts waits on, for the new socket or the credential timeout.
    func endLogin() {
        let login = state.withLock { state in
            defer { state.login = nil }
            return state.login
        }
        login?.task.cancel()
    }

    /// Settles the credentials of `socket` while it carries the traffic, ending the login it signs, and returns the
    /// phase that ended; `nil` when the traffic has moved off it.
    func settleCredentials(on socket: UInt64) -> CredentialPhase? {
        let (ended, login) = state.withLock { state -> (CredentialPhase?, Login?) in
            guard state.socket == socket else { return (nil, nil) }
            defer { state.login = nil }
            return (state.credentialPhase.settle(), state.login)
        }
        login?.task.cancel()
        return ended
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

    /// Changes the filters the subscription `id` is restored with on the sockets to come, as one that reads on with a
    /// cursor moves on: the socket carrying the traffic has the subscription already, and isn't sent them again.
    func restore(_ id: String, with filters: [Filter]) {
        state.withLock { state in
            guard state.requests[id] != nil else { return }
            state.requests[id] = filters
            if state.sentRequests[id] != nil {
                state.sentRequests[id] = filters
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
    /// How long the logins may take in all, from the challenge: their signing, then the relay's verdicts.
    let credentialTimeout: Duration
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
        credentialTimeout: Duration,
        stopwatch: Stopwatch,
        now: @escaping @Sendable () -> Date,
        log: Log = .disabled
    ) {
        self.session = session
        self.relayURL = relayURL
        self.challengeTimeout = challengeTimeout
        self.credentialTimeout = credentialTimeout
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
                    // The signing belongs to its socket: this one's login ends the one the old socket signs.
                    session.endLogin()
                    credentialPhase = try await logIn(to: challenge, with: credentials, on: socket)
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

    /// The next message on `socket`, or `nil` when none comes before the stopwatch reads `deadline`. A message that
    /// comes just as the time runs out is still returned, never lost.
    ///
    /// - Throws: ``RealtimeError/cancelled`` when the connection gives up on the setup first, so a wait given up on
    ///   never reads as one whose time ran out; and the error the socket fails with.
    func receive(
        on socket: PendingSocket,
        until deadline: Duration
    ) async throws(RealtimeError) -> SocketMessage? {
        enum Outcome: Sendable {
            case message(SocketMessage)
            case failure(RealtimeError)
            case timeUp
            /// The timer was cancelled before the time ran out.
            case cancelled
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
                guard (try? await stopwatch.sleep(until: deadline)) != nil else { return .cancelled }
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
        case .cancelled: throw .cancelled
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
