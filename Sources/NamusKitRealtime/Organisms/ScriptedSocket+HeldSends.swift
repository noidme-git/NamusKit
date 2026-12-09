extension ScriptedSocket {
    // MARK: - Holding writes

    /// Sets whether the socket holds its writes. While it does, each write waits until the test finishes it with
    /// ``completeHeldSend()`` or fails it with ``failHeldSend(with:)``; holding no longer finishes every held write.
    public func setHoldsSends(_ holds: Bool) {
        let released: [CompletionSlot<Void>] = state.withLock { state in
            state.holdsSends = holds
            guard !holds else {
                return []
            }
            defer { state.heldSends = [] }
            for held in state.heldSends {
                state.recordSent(held.message)
            }
            return state.heldSends.map(\.write)
        }
        for write in released {
            write.resolve(.success(()))
        }
    }

    /// How many writes the socket holds now.
    public var heldSendCount: Int {
        state.withLock { $0.heldSends.count }
    }

    /// The message of the next write the socket holds, waiting until it holds one.
    ///
    /// Each held write is returned once, in the order they came, whether or not it was finished meanwhile.
    ///
    /// - Throws: How the socket failed, ``RealtimeError/cancelled`` once it's closed, or when the task is cancelled
    ///   first.
    public func nextHeldSend() async throws(RealtimeError) -> SocketMessage {
        let watcher = CompletionSlot<SocketMessage>()
        let ready: Result<SocketMessage, RealtimeError>? = state.withLock { state in
            if state.heldHandedOut < state.heldLog.count {
                defer { state.heldHandedOut += 1 }
                return .success(state.heldLog[state.heldHandedOut])
            }
            if state.isClosed {
                return .failure(.cancelled)
            }
            if let failure = state.failure {
                return .failure(failure)
            }
            state.heldWatchers.append(watcher)
            return nil
        }
        if let ready {
            return try ready.get()
        }
        return try await watcher.value()
    }

    /// Finishes the oldest held write: its message counts as sent. Does nothing when no write is held.
    public func completeHeldSend() {
        let write: CompletionSlot<Void>? = state.withLock { state in
            guard !state.heldSends.isEmpty else {
                return nil
            }
            let held = state.heldSends.removeFirst()
            state.recordSent(held.message)
            return held.write
        }
        write?.resolve(.success(()))
    }

    /// Fails the oldest held write with `error`, as a write fails on a socket the server or the network ends; the
    /// message doesn't count as sent. The socket itself carries on until the test fails it. Does nothing when no write
    /// is held.
    public func failHeldSend(with error: RealtimeError) {
        let write: CompletionSlot<Void>? = state.withLock { state in
            state.heldSends.isEmpty ? nil : state.heldSends.removeFirst().write
        }
        write?.resolve(.failure(error))
    }
}
