import Foundation
import NamusKitCore
import NamusKitRealtime

/// A connection to one Nostr relay: it publishes events and collects the relay's answers, runs subscriptions, and
/// authenticates when the relay asks (NIP-42).
///
/// A relay runs on a NamusKitRealtime `WebSocketConnection`, which reconnects with backoff, checks its socket with
/// pings and moves between networks. On every new socket, the relay restores its subscriptions and sends again the
/// events it hasn't had an answer for, so a reconnect loses neither.
///
/// ```swift
/// let relay = Relay(url: URL(string: "wss://relay.example.com")!)
/// await relay.start()
///
/// let outcome = await relay.publish(event)
///
/// for await update in try await relay.subscribe(to: [Filter(authors: [friend], kinds: [.textNote])]) {
///     if case .event(let note, _) = update { show(note) }
/// }
/// ```
///
/// Relays aren't trusted: every event they send is checked to be authentic and to match the subscription's filters,
/// and is delivered once.
///
/// When the relay asks the client to authenticate, a relay given credentials answers with a signed event for each
/// key, then sends again the subscriptions and events the relay refused for want of it. To authenticate before the
/// first subscription goes out, set ``Configuration/challengeWait``.
public actor Relay {
    /// The relay's URL.
    public nonisolated let url: URL

    /// The messages the relay sends for people, `NOTICE`s, in order. Read them from one task.
    ///
    /// They're the relay's own text: show or log them only when the app trusts the relay to put nothing personal in
    /// them.
    public nonisolated let notices: AsyncStream<String>

    nonisolated let configuration: Configuration
    let connection: WebSocketConnection
    let session: RelaySession
    let sleep: @Sendable (Duration) async throws -> Void
    let now: @Sendable () -> Date
    let log: Log
    private let noticeContinuation: AsyncStream<String>.Continuation
    private let controlStream: AsyncStream<ClientMessage>
    private let controlContinuation: AsyncStream<ClientMessage>.Continuation

    /// Open subscriptions, by ID.
    private var channels: [String: Channel] = [:]
    /// Events waiting for the relay's answer, by ID.
    private var publications: [Event.ID: Publication] = [:]
    /// The last token given to a subscription or a publish; tokens are never reused.
    private var lastToken: UInt64 = 0
    private var reading: Task<Void, Never>?
    private var sending: Task<Void, Never>?

    /// Creates a relay, disconnected until ``start()`` is called.
    ///
    /// - Parameters:
    ///   - url: The relay's `wss` URL.
    ///   - connector: Opens the sockets; by default a `URLSessionWebSocketConnector` on a direct route.
    ///   - networkMonitor: Tells the connection which network the device is on; by default the system's.
    ///   - credentials: The keys to authenticate with when the relay asks (NIP-42); none by default.
    ///   - configuration: How the relay connects, waits and authenticates.
    ///   - clock: The clock every wait and timeout goes through.
    ///   - now: The current date, for the authentication events the relay signs.
    ///   - log: Where the relay logs what happens to it, under the category "nostr": outcomes and codes, with URLs
    ///     and keys redacted, never content or the relay's text. Silent by default.
    public init(
        url: URL,
        connector: some WebSocketConnector = URLSessionWebSocketConnector(),
        networkMonitor: (any NetworkMonitor)? = SystemNetworkMonitor(),
        credentials: [PrivateKey] = [],
        configuration: Configuration = Configuration(),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.url = url
        self.configuration = configuration
        self.now = now
        let sleep: @Sendable (Duration) async throws -> Void = { duration in
            try await clock.sleep(for: duration)
        }
        self.sleep = sleep
        var log = log
        log.category = "nostr"
        self.log = log
        let session = RelaySession()
        session.withState { $0.credentials = credentials }
        self.session = session
        connection = WebSocketConnection(
            request: URLRequest(url: url),
            connector: connector,
            authenticator: RelaySessionAuthenticator(
                session: session,
                relayURL: url,
                challengeWait: configuration.challengeWait,
                answerWait: configuration.publishTimeout,
                sleep: sleep,
                now: now
            ),
            networkMonitor: networkMonitor,
            configuration: configuration.connection,
            clock: clock,
            log: log
        )
        (notices, noticeContinuation) = AsyncStream.makeStream(of: String.self)
        (controlStream, controlContinuation) = AsyncStream.makeStream(of: ClientMessage.self)
    }

    deinit {
        reading?.cancel()
        sending?.cancel()
        for channel in channels.values {
            channel.continuation.finish()
        }
        noticeContinuation.finish()
        controlContinuation.finish()
    }

    /// The connection's state now: closed, connecting, open, or waiting to try again.
    public nonisolated var state: WebSocketConnection.State {
        connection.state
    }

    /// The connection's state now, and then each change, until the task iterating the stream stops.
    public nonisolated func stateUpdates() -> AsyncStream<WebSocketConnection.State> {
        connection.stateUpdates()
    }

    /// The keys the relay accepted on the current socket.
    public var authenticatedKeys: Set<PublicKey> {
        session.withState { $0.authenticatedKeys }
    }

    /// Starts connecting, and returns at once; follow ``stateUpdates()`` to see the relay open.
    ///
    /// While the connection waits to retry, it tries again at once, as for a "Retry now" button.
    public func start() async {
        if reading == nil {
            let messages = connection.messages()
            reading = Task { [weak self] in
                for await message in messages {
                    guard let self else { return }
                    await self.receive(message)
                }
            }
        }
        if sending == nil {
            let control = controlStream
            sending = Task { [connection] in
                // One message at a time, in order, so a subscription's REQ never overtakes its CLOSE.
                for await message in control {
                    try? await connection.send(.text(message.encoded()))
                }
            }
        }
        log.info("Starting \(redacted: url.absoluteString)")
        await connection.start()
    }

    /// Disconnects. Events waiting for an answer get ``PublishOutcome/failed(_:)`` with `stopped`; subscriptions stay
    /// open, and are sent again when the relay starts again.
    public func stop() async {
        log.info("Stopping \(redacted: url.absoluteString)")
        await connection.stop()
        for id in Array(publications.keys) {
            resolveAll(id, with: .failed(.stopped))
        }
    }

    /// Sets the keys to authenticate with when the relay next asks (NIP-42), replacing any given before.
    ///
    /// The relay names the keys the client authenticates as, so give only the keys whose events this relay should
    /// serve, such as those private messages are addressed to.
    public func setCredentials(_ keys: [PrivateKey]) {
        session.withState { $0.credentials = keys }
    }

    // MARK: - Publishing

    /// Publishes `event`, and returns the relay's answer: accepted, refused with its reason, or why there was none.
    ///
    /// The event waits its turn in the connection's queue, and goes out once a socket is open. If the socket drops
    /// before the relay answers, it's sent again on the next one; relays answer an event they already have with
    /// `duplicate:`, as accepted. A refusal for want of authentication waits for the relay's challenge, when the
    /// relay has credentials, and the event goes again once authenticated.
    ///
    /// The whole wait, queue included, lasts at most ``Configuration/publishTimeout``.
    public func publish(_ event: Event) async -> PublishOutcome {
        if case .closed(let reason) = connection.state {
            return .failed(reason)
        }
        lastToken += 1
        let token = lastToken
        let outcome = await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<PublishOutcome, Never>) in
                begin(event, token: token, continuation: continuation)
            }
        } onCancel: {
            Task { await self.resolve(event.id, token: token, with: .failed(.cancelled)) }
        }
        switch outcome {
        case .accepted: log.debug("Event \(redacted: event.id.hexEncodedString()) \(public: outcome)")
        default: log.notice("Event \(redacted: event.id.hexEncodedString()) \(public: outcome)")
        }
        return outcome
    }

    private func begin(_ event: Event, token: UInt64, continuation: CheckedContinuation<PublishOutcome, Never>) {
        guard !Task.isCancelled else {
            continuation.resume(returning: .failed(.cancelled))
            return
        }
        let text = ClientMessage.event(event).encoded()
        let writing = Task { [connection] in
            do throws(RealtimeError) {
                try await connection.send(.text(text))
                await self.noteWritten(event)
            } catch {
                await self.resolve(event.id, token: token, with: .failed(error))
            }
        }
        let timer = Task { [sleep, configuration] in
            do {
                try await sleep(configuration.publishTimeout)
            } catch {
                return
            }
            await self.resolve(event.id, token: token, with: .timedOut)
        }
        publications[event.id, default: Publication(event: event)].waiters[token] = Publication.Waiter(
            continuation: continuation,
            tasks: [writing, timer]
        )
    }

    /// The event is written: until the relay answers, it's sent again on every new socket.
    private func noteWritten(_ event: Event) {
        guard publications[event.id] != nil else { return }
        session.withState { $0.unanswered[event.id] = event }
    }

    /// Ends one publish of the event with `outcome`.
    private func resolve(_ id: Event.ID, token: UInt64, with outcome: PublishOutcome) {
        guard var publication = publications[id], let waiter = publication.waiters.removeValue(forKey: token) else {
            return
        }
        if publication.waiters.isEmpty {
            publications[id] = nil
            session.withState { _ = $0.unanswered.removeValue(forKey: id) }
        } else {
            publications[id] = publication
        }
        waiter.finish(with: outcome)
    }

    /// Ends every publish of the event with `outcome`.
    private func resolveAll(_ id: Event.ID, with outcome: PublishOutcome) {
        guard let publication = publications.removeValue(forKey: id) else { return }
        session.withState { _ = $0.unanswered.removeValue(forKey: id) }
        for waiter in publication.waiters.values {
            waiter.finish(with: outcome)
        }
    }

    // MARK: - Subscribing

    /// Subscribes to the events that match any of `filters`: those the relay has stored, then new ones as they come.
    ///
    /// The subscription lasts while it's iterated, and across reconnects: each new socket subscribes again.
    /// Subscribing again with the same ID replaces the subscription, and ends the old sequence.
    ///
    /// - Parameters:
    ///   - filters: Which events to deliver: those matching any of them.
    ///   - id: The subscription's ID, at most 64 characters; a random one by default.
    /// - Throws: ``NostrError/invalidSubscriptionID`` for an empty or overlong ID.
    public func subscribe(to filters: [Filter], id: String? = nil) throws(NostrError) -> Subscription {
        let id = id ?? SubscriptionID.random()
        try SubscriptionID.validate(id)
        channels.removeValue(forKey: id)?.continuation.finish()
        lastToken += 1
        let token = lastToken
        let (updates, continuation) = AsyncStream.makeStream(of: SubscriptionUpdate.self)
        continuation.onTermination = { [weak self] termination in
            guard case .cancelled = termination else { return }
            Task { await self?.endSubscription(id, token: token) }
        }
        channels[id] = Channel(
            token: token,
            filters: filters,
            continuation: continuation,
            seen: RecentEventIDs(capacity: configuration.deduplicationCapacity)
        )
        session.addRequest(id, filters: filters)
        sendControl(.request(subscriptionID: id, filters: filters))
        return Subscription(id: id, updates: updates)
    }

    /// Closes a subscription on the relay, and ends its sequence. Does nothing for one already closed.
    public func unsubscribe(_ subscription: Subscription) {
        guard let channel = channels[subscription.id] else { return }
        endSubscription(subscription.id, token: channel.token)
    }

    private func endSubscription(_ id: String, token: UInt64) {
        guard let channel = channels[id], channel.token == token else { return }
        channels[id] = nil
        session.removeRequest(id)
        channel.continuation.finish()
        sendControl(.close(subscriptionID: id))
    }

    /// Sends a message in order with the other control messages, when a socket is open or opening. Otherwise the
    /// next socket is set up from the session, so there's nothing to send now.
    private func sendControl(_ message: ClientMessage) {
        switch connection.state {
        case .open, .connecting:
            controlContinuation.yield(message)
        case .closed, .waitingToRetry, .waitingForNetwork:
            break
        }
    }

    // MARK: - Receiving

    private func receive(_ message: SocketMessage) {
        let parsed: RelayMessage
        do throws(NostrError) {
            parsed = try RelayMessage(parsing: message.text ?? "")
        } catch .unsupportedMessage {
            return
        } catch {
            log.warning("Dropped a message from \(redacted: url.absoluteString): \(error)")
            return
        }
        switch parsed {
        case .event(let id, let event):
            deliver(event, to: id)
        case .ok(let eventID, let isAccepted, let reason):
            answer(eventID, isAccepted: isAccepted, reason: reason)
        case .endOfStoredEvents(let id):
            guard var channel = channels[id], !channel.hasReachedEnd else { return }
            channel.hasReachedEnd = true
            channels[id] = channel
            channel.continuation.yield(.endOfStoredEvents)
        case .closed(let id, let reason):
            close(id, reason: reason)
        case .notice(let text):
            noticeContinuation.yield(text)
        case .authenticationChallenge(let challenge):
            answer(challenge)
        }
    }

    private func deliver(_ event: Event, to id: String) {
        guard var channel = channels[id] else { return }
        guard channel.filters.contains(where: { $0.matches(event) }) else {
            log.notice("Dropped an event from \(redacted: url.absoluteString) that its filters don't match")
            return
        }
        guard channel.seen.insert(event.id) else { return }
        channels[id] = channel
        channel.continuation.yield(.event(event, relay: url))
    }

    private func close(_ id: String, reason: RelayReason) {
        guard var channel = channels[id] else { return }
        if reason.code == .authenticationRequired, waitsForAuthentication {
            channel.authenticationRefusal = reason
            channels[id] = channel
            return
        }
        log.notice("A subscription on \(redacted: url.absoluteString) closed: \(public: reason)")
        channels[id] = nil
        session.removeRequest(id)
        channel.continuation.yield(.closed(reason, relay: url))
        channel.continuation.finish()
    }

    private func answer(_ eventID: Event.ID, isAccepted: Bool, reason: RelayReason) {
        let authenticatedKey = session.withState { $0.pendingAuthentications.removeValue(forKey: eventID) }
        if let authenticatedKey {
            noteAuthentication(of: authenticatedKey, isAccepted: isAccepted, reason: reason)
            return
        }
        guard var publication = publications[eventID] else { return }
        if !isAccepted, reason.code == .authenticationRequired, waitsForAuthentication {
            publication.authenticationRefusal = reason
            publications[eventID] = publication
            return
        }
        resolveAll(eventID, with: isAccepted ? .accepted(reason) : .refused(reason))
    }

    // MARK: - Authenticating

    /// Whether a refusal for want of authentication may still pass: there are credentials, and the relay hasn't
    /// accepted any on this socket.
    private var waitsForAuthentication: Bool {
        session.withState { !$0.credentials.isEmpty && $0.authenticatedKeys.isEmpty }
    }

    /// Answers the relay's challenge with one authentication event for each key.
    private func answer(_ challenge: String) {
        let credentials = session.withState { $0.credentials }
        guard !credentials.isEmpty else { return }
        var pending: [Event.ID: PublicKey] = [:]
        var events: [Event] = []
        for key in credentials {
            guard let event = try? Self.authenticationEvent(challenge: challenge, relayURL: url, key: key, at: now())
            else { continue }
            pending[event.id] = key.publicKey
            events.append(event)
        }
        session.withState { state in
            state.challenge = challenge
            state.pendingAuthentications = pending
            state.authenticatedKeys = []
        }
        log.info("Authenticating to \(redacted: url.absoluteString) with \(events.count) keys")
        for event in events {
            sendControl(.authentication(event))
        }
    }

    private func noteAuthentication(of key: PublicKey, isAccepted: Bool, reason: RelayReason) {
        let isSettled = session.withState { state in
            if isAccepted {
                state.authenticatedKeys.insert(key)
            }
            return state.pendingAuthentications.isEmpty
        }
        if isAccepted {
            log.info("Authenticated \(redacted: key.hexEncodedString()) to \(redacted: url.absoluteString)")
            sendAgainAfterAuthentication()
        } else {
            log.notice("\(redacted: url.absoluteString) refused to authenticate a key: \(public: reason)")
            if isSettled, !session.isAuthenticated {
                failWaitingForAuthentication()
            }
        }
    }

    /// Sends again what the relay refused for want of authentication, now that it accepted a key.
    private func sendAgainAfterAuthentication() {
        for (id, channel) in channels where channel.authenticationRefusal != nil {
            channels[id]?.authenticationRefusal = nil
            sendControl(.request(subscriptionID: id, filters: channel.filters))
        }
        for (id, publication) in publications where publication.authenticationRefusal != nil {
            publications[id]?.authenticationRefusal = nil
            sendControl(.event(publication.event))
        }
    }

    /// Ends with the relay's refusal what waited for an authentication the relay didn't accept.
    private func failWaitingForAuthentication() {
        for (id, channel) in channels {
            guard let reason = channel.authenticationRefusal else { continue }
            channels[id] = nil
            session.removeRequest(id)
            channel.continuation.yield(.closed(reason, relay: url))
            channel.continuation.finish()
        }
        for (id, publication) in publications {
            guard let reason = publication.authenticationRefusal else { continue }
            resolveAll(id, with: .refused(reason))
        }
    }

    /// The event that authenticates `key` to the relay at `relayURL` for `challenge` (NIP-42): kind 22242, with the
    /// relay's URL and the challenge as tags.
    static func authenticationEvent(
        challenge: String,
        relayURL: URL,
        key: PrivateKey,
        at date: Date
    ) throws(NostrError) -> Event {
        try UnsignedEvent(
            author: key.publicKey,
            kind: .clientAuthentication,
            tags: [Event.Tag("relay", [relayURL.absoluteString]), Event.Tag("challenge", [challenge])],
            createdAt: date
        ).signed(with: key)
    }
}

extension Relay {
    /// An open subscription.
    struct Channel {
        let token: UInt64
        let filters: [Filter]
        let continuation: AsyncStream<SubscriptionUpdate>.Continuation
        var seen: RecentEventIDs
        var hasReachedEnd = false
        /// The relay's refusal, while the subscription waits to be sent again once authenticated.
        var authenticationRefusal: RelayReason?
    }

    /// An event waiting for the relay's answer, and everybody waiting for it.
    struct Publication {
        /// One call to ``Relay/publish(_:)`` waiting for its outcome.
        struct Waiter {
            let continuation: CheckedContinuation<PublishOutcome, Never>
            /// The write and the timer, cancelled once the outcome is known.
            let tasks: [Task<Void, Never>]

            func finish(with outcome: PublishOutcome) {
                tasks.forEach { $0.cancel() }
                continuation.resume(returning: outcome)
            }
        }

        let event: Event
        var waiters: [UInt64: Waiter] = [:]
        /// The relay's refusal, while the event waits to be sent again once authenticated.
        var authenticationRefusal: RelayReason?
    }
}
