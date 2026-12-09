import Synchronization

/// Hands what a source receives, one receive at a time, to the callers waiting for it, so that cancelling a receive
/// loses nothing.
///
/// The source takes one receive at a time, and keeps one outstanding while anybody waits. A result it delivers to a
/// caller that has stopped waiting goes to the next caller instead, and one that comes while nobody waits is kept for
/// the next call. `URLSessionWebSocketTask` is such a source: its receive can't be withdrawn once asked for.
final class ReceiveBuffer: Sendable {
    /// Takes what one receive gave.
    typealias Completion = @Sendable (Result<SocketMessage, RealtimeError>) -> Void

    private struct State {
        /// Whether the source has a receive outstanding.
        var isReceiving = false
        /// What came for callers that had stopped waiting, oldest first.
        var unclaimed: [Result<SocketMessage, RealtimeError>] = []
        var receivers: [CompletionSlot<SocketMessage>] = []
    }

    private let receiveFromSource: @Sendable (@escaping Completion) -> Void
    private let state = Mutex(State())

    /// Creates a buffer over a source.
    ///
    /// - Parameter receiveFromSource: Asks the source for its next result, which it hands to the completion once, on
    ///   any thread. It's called again only after the completion.
    init(receiveFromSource: @escaping @Sendable (@escaping Completion) -> Void) {
        self.receiveFromSource = receiveFromSource
    }

    /// The next result from the source: one kept from before, or the next to come.
    ///
    /// - Throws: How the source's receive failed, or ``RealtimeError/cancelled`` when the task is cancelled first.
    func receive() async throws(RealtimeError) -> SocketMessage {
        let receiver = CompletionSlot<SocketMessage>()
        let (ready, startsReceiving): (Result<SocketMessage, RealtimeError>?, Bool) = state.withLock { state in
            if !state.unclaimed.isEmpty {
                return (Optional(state.unclaimed.removeFirst()), false)
            }
            state.receivers.append(receiver)
            defer { state.isReceiving = true }
            return (nil, !state.isReceiving)
        }
        if let ready {
            return try ready.get()
        }
        if startsReceiving {
            receiveNext()
        }
        return try await receiver.value()
    }

    /// Asks the source for its next result, for the first caller still waiting, and goes on while callers wait.
    private func receiveNext() {
        receiveFromSource { [self] outcome in
            let goesOn = state.withLock { state in
                var isClaimed = false
                while !isClaimed, !state.receivers.isEmpty {
                    isClaimed = state.receivers.removeFirst().resolve(outcome)
                }
                if !isClaimed {
                    state.unclaimed.append(outcome)
                }
                state.receivers.removeAll { $0.isOpen == false }
                state.isReceiving = !state.receivers.isEmpty
                return state.isReceiving
            }
            if goesOn {
                receiveNext()
            }
        }
    }
}
