/// A Tor client the app starts, stops and watches, and whose SOCKS5 proxy carries its traffic once it's ready.
///
/// ``EmbeddedTorClient`` runs a ``TorEngine`` inside the app; ``InMemoryTorClient`` stands in for one in tests and
/// previews. Requests and sockets reach a client through a ``TorRoute``.
///
/// ```swift
/// await client.start()
/// let proxy = try await client.proxy()  // waits for the bootstrap; throws if it fails
/// ```
public protocol TorClient: Sendable {
    /// Where the client is now.
    var state: TorState { get async }

    /// A stream of the client's state: the state when it's made, then each change, in order, until the stream is
    /// dropped. A reader that falls far behind skips to the newest states.
    func stateUpdates() -> AsyncStream<TorState>

    /// Starts the client, if it's off or failed. Does nothing while it's starting or ready, so a bootstrap under way
    /// keeps what it has downloaded.
    func start() async

    /// Stops the client, a bootstrap under way included, and moves it to ``TorState/off``.
    func stop() async
}

extension TorClient {
    /// The proxy that carries connections through Tor: at once while the client is ready, or once a bootstrap under
    /// way finishes.
    ///
    /// It never starts the client, and never offers any other way out: when the client can't become ready, it throws.
    ///
    /// - Throws: The reason in ``TorState/failed(_:)`` when the client has failed or fails while this waits,
    ///   ``TorError/notRunning`` when it's off or stops while this waits, and ``TorError/cancelled`` when the waiting
    ///   task is cancelled.
    public func proxy() async throws(TorError) -> SOCKSProxy {
        for await state in stateUpdates() {
            switch state {
            case .ready(let proxy): return proxy
            case .failed(let error): throw error
            case .off: throw .notRunning
            case .starting: continue
            }
        }
        throw Task.isCancelled ? .cancelled : .notRunning
    }
}
