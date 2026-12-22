import NamusKitCore
import Synchronization

/// A Tor client that runs nothing: it moves to the states it's given, for tests and previews.
///
/// By default it starts straight into ``TorState/ready(_:)`` on a proxy at `127.0.0.1:9050`. Give it another state
/// to start into, or move it through states by hand with ``move(to:)``:
///
/// ```swift
/// let client = InMemoryTorClient(stateAfterStart: .starting(progress: 0.4))
/// await client.start()
/// client.move(to: .failed(.bootstrapTimedOut))
/// ```
///
/// Like the other kits' stand-ins, it doesn't log.
public final class InMemoryTorClient: TorClient {
    private struct Counts {
        var starts = 0
        var stops = 0
    }

    /// The state ``start()`` moves the client to from off or failed.
    public let stateAfterStart: TorState
    private let broadcast: StateBroadcast<TorState>
    private let counts = Mutex(Counts())

    /// Creates a client.
    ///
    /// - Parameters:
    ///   - state: The state it's in at first; off by default.
    ///   - stateAfterStart: The state ``start()`` moves it to; ready on `127.0.0.1:9050` by default.
    public init(
        state: TorState = .off,
        stateAfterStart: TorState = .ready(.standardTor)
    ) {
        broadcast = StateBroadcast(state)
        self.stateAfterStart = stateAfterStart
    }

    /// Where the client is now.
    public var state: TorState {
        broadcast.state
    }

    /// How many times ``start()`` has been called.
    public var startCount: Int {
        counts.withLock { $0.starts }
    }

    /// How many times ``stop()`` has been called.
    public var stopCount: Int {
        counts.withLock { $0.stops }
    }

    /// A stream of the client's state: the state when it's made, then each change, in order.
    public func stateUpdates() -> AsyncStream<TorState> {
        broadcast.makeStream()
    }

    /// Returns once at least `count` streams of the client's state are open: a test's hook to know a reader, such as
    /// ``TorClient/proxy()``, is waiting before it moves the client.
    func waitForWatchers(count: Int) async {
        await broadcast.waitForWatchers(count: count)
    }

    /// Moves the client to ``stateAfterStart`` if it's off or failed; does nothing while it's starting or ready.
    public func start() async {
        counts.withLock { $0.starts += 1 }
        switch state {
        case .starting, .ready: return
        case .off, .failed: broadcast.publish(stateAfterStart)
        }
    }

    /// Moves the client to off.
    public func stop() async {
        counts.withLock { $0.stops += 1 }
        broadcast.publish(.off)
    }

    /// Moves the client to `state`, as a running client moves when its bootstrap progresses, finishes or fails.
    ///
    /// - Parameter state: The state to move to.
    public func move(to state: TorState) {
        broadcast.publish(state)
    }
}
