import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitRealtime

/// A connection to one Nostr relay: it publishes events and collects the relay's answers, runs subscriptions, and
/// presents credentials when the relay asks (NIP-42).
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
/// When the relay challenges the client for credentials (NIP-42), a relay given ``RelayCredential``s answers with a
/// login for each, signed by its signer, then sends again the subscriptions and events the relay refused for want of
/// them. A signer may take a while, as one that asks a person does: what the relay refused waits for it, and for the
/// relay's verdicts, at most ``Configuration/credentialTimeout`` from the challenge. To present them before the first
/// subscription goes out, set ``Configuration/challengeTimeout``.
///
/// Each event takes a write from the relay's write budget before it goes, as its ``Pacing`` sizes it, the most urgent
/// first, and waits at most the pacing's ``Pacing/maximumWait`` for it; logins, subscriptions and their ends take none,
/// and neither does an event the relay sends again. When the relay refuses an event as too many (`rate-limited:`),
/// every write waits the time it asks for, or a second when it asks for none.
public actor Relay {
    /// The relay's URL.
    public nonisolated let url: URL

    /// The messages the relay sends for people, `NOTICE`s, in order. Read them from one task.
    ///
    /// The stream keeps the newest 64 notices nobody has read, so a relay that sends many costs no more memory than
    /// that when the app never reads them.
    ///
    /// They're the relay's own text: show or log them only when the app trusts the relay to put nothing personal in
    /// them.
    public nonisolated let notices: AsyncStream<String>

    /// How many unread notices ``notices`` keeps.
    static let noticeQueueCapacity = 64

    /// The messages the relay sends of a type this kit doesn't read, such as its own reports, in order: read them from
    /// one task.
    ///
    /// The stream keeps the newest 64 nobody has read, dropping the oldest, so a relay that sends many costs no more
    /// memory than that when the app never reads them. They're the relay's own text: check each before acting on it.
    public nonisolated let otherFrames: AsyncStream<OtherFrame>

    /// How many unread messages ``otherFrames`` keeps.
    static let otherFrameQueueCapacity = 64

    nonisolated let configuration: Configuration
    /// How the app asked for the relay's events to be paced, or `nil` when they aren't.
    nonisolated let pacing: Pacing?
    /// Makes a write budget of a pacing, on the relay's clock and logging to its log.
    nonisolated let makeWriteBudget: @Sendable (Pacing) -> WriteBudget
    nonisolated let connection: WebSocketConnection
    nonisolated let session: RelaySession
    /// The relay's clock, started when the relay was made: every wait and timeout goes through it.
    let stopwatch: Stopwatch
    let now: @Sendable () -> Date
    let log: Log
    let noticeContinuation: AsyncStream<String>.Continuation
    let otherFrameContinuation: AsyncStream<OtherFrame>.Continuation
    let controlStream: AsyncStream<ClientMessage>
    let controlContinuation: AsyncStream<ClientMessage>.Continuation

    /// The budget each event takes a write from before it goes, and the pacing it's made of: the app's, no faster
    /// than the write buckets the relay publishes. `nil` when events aren't paced.
    var writeBudget: (pacing: Pacing, budget: WriteBudget)?
    /// Open subscriptions, by ID.
    var channels: [String: SubscriptionChannel] = [:]
    /// Events waiting for the relay's answer, by ID.
    var publications: [Event.ID: PendingPublication] = [:]
    /// Counts waiting for the relay's answer, by subscription ID.
    var counts: [String: PendingCount] = [:]
    /// The last token given to a subscription, a publish or a credential deadline; tokens are never reused.
    var lastToken: UInt64 = 0
    /// For each subscription ID, how many CLOSEs went into the control queue and aren't written yet.
    var queuedCloses: [String: Int] = [:]
    /// The messages on the current socket that failed their checks, for the report once it ends.
    var rejectedMessages = RejectedMessages()
    /// The timer that bounds the wait for the relay on the current socket's credentials: for a challenge after a
    /// refusal for want of them, or for its verdicts on the responses.
    var credentialDeadline: CredentialDeadline?
    private var reading: Task<Void, Never>?
    private var sending: Task<Void, Never>?
    /// Follows the connection's state: sends a socket that opens the subscriptions made while it was set up, and
    /// reports what failed its checks on a socket once the connection leaves it.
    private var following: Task<Void, Never>?

    /// Creates a relay, disconnected until ``start()`` is called.
    ///
    /// - Parameters:
    ///   - url: The relay's `wss` URL.
    ///   - connector: Opens the sockets; by default a `URLSessionWebSocketConnector` on a direct route.
    ///   - networkMonitor: Tells the connection which network the device is on; by default the system's.
    ///   - credentials: The keys to present when the relay challenges the client (NIP-42), as
    ///     ``setCredentials(_:)-([RelayCredential])`` takes them; none by default.
    ///   - configuration: How the relay connects, waits and presents credentials.
    ///   - pacing: How fast the relay sends events, from a write budget on `clock`; by default 30 at once, then 1.5 a
    ///     second, with writes left for the more urgent. `nil` sends each event at once.
    ///   - clock: The clock every wait and timeout goes through.
    ///   - now: The current date, for the logins the relay's credentials sign, the expiry of the events it delivers
    ///     and where a subscription's ``ReadCursor`` reads on from.
    ///   - log: Where the relay logs what happens to it, under the category "nostr.relay": outcomes and codes, with
    ///     URLs, keys and IDs redacted, never content or the relay's text. Its connection logs under "realtime", and
    ///     its write budget under "api.write-budget", with counts only. Silent by default. The default connector and
    ///     network monitor are made without it, so they log nothing: to log what they do too, pass a
    ///     `URLSessionWebSocketConnector` and a `SystemNetworkMonitor` made with this log, as Getting Started shows.
    public init(
        url: URL,
        connector: some WebSocketConnector = URLSessionWebSocketConnector(),
        networkMonitor: (any NetworkMonitor)? = SystemNetworkMonitor(),
        credentials: [RelayCredential] = [],
        configuration: Configuration = Configuration(),
        pacing: Pacing? = Pacing(),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.url = url
        self.configuration = configuration
        self.now = now
        let stopwatch = Stopwatch(clock)
        self.stopwatch = stopwatch
        let makeWriteBudget = Self.writeBudgetMaker(on: clock, log: log)
        self.pacing = pacing
        self.makeWriteBudget = makeWriteBudget
        writeBudget = pacing.map { ($0, makeWriteBudget($0)) }
        var log = log
        log.category = "nostr.relay"
        self.log = log
        let session = RelaySession()
        self.session = session
        var connectionConfiguration = configuration.connection
        if configuration.challengeTimeout > .zero {
            // A new socket's setup may wait for the challenge, then for the verdicts: the attempt allows for both.
            connectionConfiguration.authenticationTimeout += configuration.challengeTimeout
                + configuration.credentialTimeout
        }
        connection = WebSocketConnection(
            request: URLRequest(url: url),
            connector: connector,
            authenticator: RelaySocketSetup(
                session: session,
                relayURL: url,
                challengeTimeout: configuration.challengeTimeout,
                credentialTimeout: configuration.credentialTimeout,
                stopwatch: stopwatch,
                now: now,
                log: log
            ),
            networkMonitor: networkMonitor,
            configuration: connectionConfiguration,
            clock: clock,
            log: log
        )
        (notices, noticeContinuation) = AsyncStream.makeStream(
            of: String.self,
            bufferingPolicy: .bufferingNewest(Self.noticeQueueCapacity)
        )
        (otherFrames, otherFrameContinuation) = AsyncStream.makeStream(
            of: OtherFrame.self,
            bufferingPolicy: .bufferingNewest(Self.otherFrameQueueCapacity)
        )
        (controlStream, controlContinuation) = AsyncStream.makeStream(of: ClientMessage.self)
        keep(credentials)
    }

    /// Creates a relay that presents `credentials`, each key signing in the app's memory, as the initialiser that takes
    /// a ``RelayCredential`` for each key does with a ``LocalSigner``.
    @available(
        *, deprecated,
        message: "Pass RelayCredential(signer: LocalSigner(key)) for each key; this form goes before 0.1.0."
    )
    @_disfavoredOverload
    public init(
        url: URL,
        connector: some WebSocketConnector = URLSessionWebSocketConnector(),
        networkMonitor: (any NetworkMonitor)? = SystemNetworkMonitor(),
        credentials: [PrivateKey],
        configuration: Configuration = Configuration(),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.init(
            url: url,
            connector: connector,
            networkMonitor: networkMonitor,
            credentials: credentials.map { RelayCredential(signer: LocalSigner($0)) },
            configuration: configuration,
            clock: clock,
            now: now,
            log: log
        )
    }

    /// Makes the write budget of a pacing on `clock`, logging to `log`.
    private static func writeBudgetMaker(
        on clock: some Clock<Duration>,
        log: Log
    ) -> @Sendable (Pacing) -> WriteBudget {
        { pacing in
            WriteBudget(
                burst: pacing.burst,
                refillPerSecond: pacing.refillPerSecond,
                reserves: pacing.reserves,
                clock: clock,
                log: log
            )
        }
    }

    deinit {
        session.withState { $0.login }?.task.cancel()
        reading?.cancel()
        sending?.cancel()
        following?.cancel()
        credentialDeadline?.task.cancel()
        for channel in channels.values {
            channel.continuation.finish()
        }
        noticeContinuation.finish()
        otherFrameContinuation.finish()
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

    /// The keys the relay accepted as credentials on the current socket.
    public var acceptedKeys: Set<PublicKey> {
        session.withState { $0.acceptedKeys }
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
        if following == nil {
            let states = connection.stateUpdates()
            following = Task { [weak self] in
                for await state in states {
                    guard let self else { return }
                    await self.connectionMoved(to: state)
                }
            }
        }
        if sending == nil {
            let control = controlStream
            sending = Task { [connection, weak self] in
                // One message at a time, in order, so a subscription's REQ never overtakes its CLOSE.
                for await message in control {
                    try? await connection.send(.text(message.encoded()))
                    if case .close(let id) = message {
                        await self?.noteCloseWritten(id)
                    }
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
        reportRejectedMessages()
        await connection.stop()
        for id in Array(publications.keys) {
            resolveAll(id, with: .failed(.stopped))
        }
    }

    /// Sets the keys to present when the relay next challenges the client (NIP-42), replacing any given before.
    ///
    /// The relay learns every key presented to it, so give only the keys whose events this relay should serve, such
    /// as those private messages are addressed to. A key given twice is presented once, with its first credential,
    /// and only the first ``Configuration/maxCredentialsPerSocket`` keys are presented: the rest are left out, and
    /// logged.
    public func setCredentials(_ credentials: [RelayCredential]) {
        let count = keep(credentials)
        log.notice("Credentials for \(redacted: url.absoluteString) changed: \(count) key(s)")
    }

    /// Sets the keys to present, each signing in the app's memory, as ``setCredentials(_:)-([RelayCredential])``
    /// does with a ``LocalSigner`` for each.
    @available(
        *, deprecated,
        message: "Pass RelayCredential(signer: LocalSigner(key)) for each key; this form goes before 0.1.0."
    )
    @_disfavoredOverload
    public func setCredentials(_ keys: [PrivateKey]) {
        setCredentials(keys.map { RelayCredential(signer: LocalSigner($0)) })
    }

    /// Keeps `credentials` for the challenges to come: the first for each key, and at most
    /// ``Configuration/maxCredentialsPerSocket`` of them, logging those it leaves out. Returns how many it keeps.
    @discardableResult
    private nonisolated func keep(_ credentials: [RelayCredential]) -> Int {
        let limit = configuration.maxCredentialsPerSocket
        let presentable = RelayCredential.presentable(credentials, limit: limit)
        session.withState { $0.credentials = presentable }
        if presentable.count < credentials.count {
            log.warning("""
                Left out \(credentials.count - presentable.count) of \(credentials.count) credentials for \
                \(redacted: url.absoluteString): a socket presents at most \(limit) key(s), each once
                """)
        }
        return presentable.count
    }
}
