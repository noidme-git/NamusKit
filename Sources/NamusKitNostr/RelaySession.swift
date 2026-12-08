import Foundation
import NamusKitRealtime
import Synchronization

/// What a relay keeps per socket, and what a ``Relay`` restores on each new one: its subscriptions, the events it
/// hasn't answered yet, and who the socket is authenticated as.
///
/// The relay's actor and its ``RelaySessionAuthenticator`` both read and change it, so it lives behind a lock rather
/// than on the actor, and holds no reference back to the relay.
final class RelaySession: Sendable {
    struct State {
        /// The open subscriptions, restored on every new socket.
        var requests: [String: [Filter]] = [:]
        /// The order subscriptions were opened in, so they're restored in that order.
        var requestOrder: [String] = []
        /// Events written and not answered yet, sent again on a new socket.
        var unanswered: [Event.ID: Event] = [:]
        /// The keys to authenticate with when the relay asks.
        var credentials: [PrivateKey] = []
        /// The relay's challenge on the current socket, once it has sent one.
        var challenge: String?
        /// Authentication events sent on the current socket and not answered yet, by ID.
        var pendingAuthentications: [Event.ID: PublicKey] = [:]
        /// The keys the relay accepted on the current socket.
        var authenticatedKeys: Set<PublicKey> = []
    }

    private let state = Mutex(State())

    /// Reads or changes the state under the lock.
    func withState<Result>(_ body: (inout State) -> Result) -> Result {
        state.withLock { body(&$0) }
    }

    /// What a new socket must be told.
    struct SocketSetup {
        /// The subscriptions, in the order they were opened.
        let requests: [ClientMessage]
        /// The events still unanswered.
        let unanswered: [Event]
        /// The keys to authenticate with.
        let credentials: [PrivateKey]
    }

    /// Forgets what belonged to the last socket, and returns what the new one must be told.
    func beginSocket() -> SocketSetup {
        state.withLock { state in
            state.challenge = nil
            state.pendingAuthentications = [:]
            state.authenticatedKeys = []
            let requests = state.requestOrder.compactMap { id in
                state.requests[id].map { ClientMessage.request(subscriptionID: id, filters: $0) }
            }
            return SocketSetup(
                requests: requests,
                unanswered: Array(state.unanswered.values),
                credentials: state.credentials
            )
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

    /// Removes a subscription, so it isn't restored.
    func removeRequest(_ id: String) {
        state.withLock { state in
            if state.requests.removeValue(forKey: id) != nil {
                state.requestOrder.removeAll { $0 == id }
            }
        }
    }

    /// Whether the relay accepted any key on the current socket.
    var isAuthenticated: Bool {
        state.withLock { !$0.authenticatedKeys.isEmpty }
    }

    /// Whether there are keys to authenticate with.
    var hasCredentials: Bool {
        state.withLock { !$0.credentials.isEmpty }
    }
}

/// Runs on every new socket of a relay's connection: answers the relay's authentication challenge if it comes at
/// once (NIP-42), then restores the relay's subscriptions and sends again the events it hasn't answered.
///
/// A challenge that comes later, once the socket is open, is answered by the ``Relay`` itself.
struct RelaySessionAuthenticator: SocketAuthenticator {
    let session: RelaySession
    let relayURL: URL
    /// How long to wait for a challenge before going on without one; zero to not wait.
    let challengeWait: Duration
    /// How long to wait for the relay to answer the authentication.
    let answerWait: Duration
    let sleep: @Sendable (Duration) async throws -> Void
    let now: @Sendable () -> Date

    func authenticate(_ socket: PendingSocket) async throws {
        let setup = session.beginSocket()
        if !setup.credentials.isEmpty, challengeWait > .zero,
           let first = try await receive(on: socket, within: challengeWait) {
            if case .authenticationChallenge(let challenge)? = try? RelayMessage(parsing: first.text ?? "") {
                try await answer(challenge, with: setup.credentials, on: socket)
            } else {
                socket.forward(first)
            }
        }
        for request in setup.requests {
            try await socket.send(.text(request.encoded()))
        }
        for event in setup.unanswered {
            try await socket.send(.text(ClientMessage.event(event).encoded()))
        }
    }

    /// Sends one authentication event for each key, and waits for the relay's answers, passing on whatever else it
    /// sends meanwhile. Keys it doesn't answer in time count as not accepted.
    private func answer(_ challenge: String, with credentials: [PrivateKey], on socket: PendingSocket) async throws {
        var pending: [Event.ID: PublicKey] = [:]
        for key in credentials {
            let event = try Relay.authenticationEvent(challenge: challenge, relayURL: relayURL, key: key, at: now())
            pending[event.id] = key.publicKey
            try await socket.send(.text(ClientMessage.authentication(event).encoded()))
        }
        session.withState { state in
            state.challenge = challenge
            state.pendingAuthentications = pending
        }
        var accepted: Set<PublicKey> = []
        while !pending.isEmpty, let message = try await receive(on: socket, within: answerWait) {
            if case .eventResult(let id, let isAccepted, _)? = try? RelayMessage(parsing: message.text ?? ""),
               let key = pending.removeValue(forKey: id) {
                if isAccepted {
                    accepted.insert(key)
                }
            } else {
                socket.forward(message)
            }
        }
        session.withState { state in
            state.pendingAuthentications = [:]
            state.authenticatedKeys = accepted
        }
    }

    /// The next message on `socket`, or `nil` when none comes within `limit`. A message that comes just as the time
    /// runs out is still returned, never lost.
    private func receive(
        on socket: PendingSocket,
        within limit: Duration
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
            group.addTask { [sleep] in
                try? await sleep(limit)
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
