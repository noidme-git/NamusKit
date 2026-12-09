import NamusKitCore
import Synchronization

/// The messages a connection has received and the app hasn't read yet, bounded so a reader that falls behind slows the
/// sockets down instead of filling memory.
///
/// Readers pull: each message goes to the reader waiting longest, and stays here until a reader takes it, so a reader
/// that stops waiting loses nothing. The sockets' receive loops wait for room before each receive, so at most the
/// capacity waits unread, plus one for each socket that was already receiving.
///
/// It logs, under the connection's category, when it starts holding the receives back and when the reader has caught
/// up: once for each run of receives that waited, however long, never once for each.
final class Inbox: Sendable {
    private struct State {
        var unread: [SocketMessage] = []
        var readers: [CompletionSlot<SocketMessage?>] = []
        var roomWaiters: [CompletionSlot<Void>] = []
        var isFinished = false
        /// How many receives in a row have waited for room; none once one finds room at once.
        var heldReceives = 0
    }

    /// How many messages may wait unread before the receive loops pause; at least 1.
    let capacity: Int
    private let log: Log
    private let state = Mutex(State())

    /// Creates an empty inbox.
    ///
    /// - Parameters:
    ///   - capacity: How many messages may wait unread before the receive loops pause; at least 1.
    ///   - log: Where the inbox logs, under "realtime", when it holds the receives back and when they go on.
    init(capacity: Int, log: Log = .disabled) {
        self.capacity = max(1, capacity)
        var log = log
        log.category = "realtime"
        self.log = log
    }

    /// How many messages wait unread.
    var unreadCount: Int {
        state.withLock { $0.unread.count }
    }

    /// How many readers wait for a message now.
    var waitingReaderCount: Int {
        state.withLock { $0.readers.count { $0.isWaiting } }
    }

    /// Whether a receive loop waits for room now, holding its socket's next receive back.
    var isHoldingBackReceives: Bool {
        state.withLock { $0.roomWaiters.contains { $0.isWaiting } }
    }

    /// Adds a message: to the reader waiting longest, or behind the unread ones. Does nothing once finished.
    func add(_ message: SocketMessage) {
        state.withLock { state in
            guard !state.isFinished else {
                return
            }
            while !state.readers.isEmpty {
                if state.readers.removeFirst().resolve(.success(message)) {
                    return
                }
            }
            state.unread.append(message)
        }
    }

    /// Returns once fewer than ``capacity`` messages wait unread, or the inbox is finished.
    ///
    /// The first receive of a run that has to wait logs that the reads are held back; the first after the run that
    /// finds room at once logs that the reader caught up, and how many receives waited.
    ///
    /// - Throws: ``RealtimeError/cancelled`` when the waiting task is cancelled first.
    func waitForRoom() async throws(RealtimeError) {
        let room = CompletionSlot<Void>()
        let (hasRoom, heldReceives) = state.withLock { state in
            if state.isFinished || state.unread.count < capacity {
                defer { state.heldReceives = 0 }
                return (true, state.heldReceives)
            }
            state.roomWaiters.append(room)
            state.heldReceives += 1
            return (false, state.heldReceives)
        }
        if hasRoom {
            if heldReceives > 0 {
                log.notice("The reader caught up, after \(heldReceives) receive(s) waited for room")
            }
            return
        }
        if heldReceives == 1 {
            log.notice("\(capacity) messages wait unread: holding the socket's reads back")
        }
        try await room.value()
    }

    /// The oldest unread message, waiting until one comes; `nil` once the inbox is finished and read to the end, or
    /// when the waiting task is cancelled first.
    func next() async -> SocketMessage? {
        let reader = CompletionSlot<SocketMessage?>()
        let (ready, roomWaiters): (SocketMessage??, [CompletionSlot<Void>]) = state.withLock { state in
            if !state.unread.isEmpty {
                let message = state.unread.removeFirst()
                guard state.unread.count < capacity else {
                    return (.some(message), [])
                }
                defer { state.roomWaiters = [] }
                return (.some(message), state.roomWaiters)
            }
            if state.isFinished {
                return (.some(nil), [])
            }
            state.readers.append(reader)
            return (nil, [])
        }
        for waiter in roomWaiters {
            waiter.resolve(.success(()))
        }
        if let ready {
            return ready
        }
        return try? await reader.value()
    }

    /// Ends the inbox: readers get what's unread, then `nil`, and the receive loops stop waiting for room.
    func finish() {
        let (readers, roomWaiters) = state.withLock { state in
            state.isFinished = true
            defer {
                state.readers = []
                state.roomWaiters = []
            }
            return (state.readers, state.roomWaiters)
        }
        readers.forEach { $0.resolve(.success(nil)) }
        roomWaiters.forEach { $0.resolve(.success(())) }
    }
}
