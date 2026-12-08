import Synchronization

/// The messages a connection has received and the app hasn't read yet, bounded so a reader that falls behind slows the
/// sockets down instead of filling memory.
///
/// Readers pull: each message goes to the reader waiting longest, and stays here until a reader takes it, so a reader
/// that stops waiting loses nothing. The sockets' receive loops wait for room before each receive, so at most the
/// capacity waits unread, plus one for each socket that was already receiving.
final class Inbox: Sendable {
    private struct State {
        var unread: [SocketMessage] = []
        var readers: [CompletionSlot<SocketMessage?>] = []
        var roomWaiters: [CompletionSlot<Void>] = []
        var isFinished = false
    }

    /// How many messages may wait unread before the receive loops pause; at least 1.
    let capacity: Int
    private let state = Mutex(State())

    init(capacity: Int) {
        self.capacity = max(1, capacity)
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
    /// - Throws: ``RealtimeError/cancelled`` when the waiting task is cancelled first.
    func waitForRoom() async throws(RealtimeError) {
        let room = CompletionSlot<Void>()
        let hasRoom = state.withLock { state in
            if state.isFinished || state.unread.count < capacity {
                return true
            }
            state.roomWaiters.append(room)
            return false
        }
        if !hasRoom {
            try await room.value()
        }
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
