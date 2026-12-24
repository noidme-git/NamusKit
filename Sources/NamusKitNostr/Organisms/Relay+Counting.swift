import Foundation

extension Relay {
    /// Asks the relay how many of its stored events match any of `filters` (NIP-45), and waits at most `timeout` for
    /// its answer.
    ///
    /// The request goes out only on an open socket, and isn't sent again on a new one: a count is a question of the
    /// moment, which a reconnect may as well ask afresh.
    ///
    /// - Returns: The relay's count; or, as the failure, ``NostrError/unsupportedByRelay(nip:)`` with 45 when the relay
    ///   closes the request, as one that doesn't count does; ``NostrError/noRelayAnswered`` when its connection isn't
    ///   open, or no answer comes in time; and ``NostrError/cancelled`` when the task is cancelled.
    func count(_ filters: [Filter], timeout: Duration) async -> Result<CountResult, NostrError> {
        guard connection.state == .open else {
            log.debug("Didn't count on \(redacted: url.absoluteString): its connection isn't open")
            return .failure(.noRelayAnswered)
        }
        let id = SubscriptionID.random()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                beginCount(id, filters: filters, timeout: timeout, continuation: continuation)
            }
        } onCancel: {
            Task { await self.finishCount(id, with: .failure(.cancelled)) }
        }
    }

    /// Sends the count `id`, and keeps `continuation` for the relay's answer, which a timer ends after `timeout`.
    private func beginCount(
        _ id: String,
        filters: [Filter],
        timeout: Duration,
        continuation: CheckedContinuation<Result<CountResult, NostrError>, Never>
    ) {
        guard !Task.isCancelled else {
            log.debug("Stopped the count \(redacted: id): its task was cancelled")
            continuation.resume(returning: .failure(.cancelled))
            return
        }
        let timer = Task { [stopwatch] in
            do {
                try await stopwatch.sleep(for: timeout)
            } catch {
                return
            }
            self.finishCount(id, with: .failure(.noRelayAnswered))
        }
        counts[id] = PendingCount(continuation: continuation, timer: timer)
        log.info("Counting \(redacted: id) on \(redacted: url.absoluteString), with \(filters.count) filter(s)")
        enqueueControl(.count(subscriptionID: id, filters: filters))
    }

    /// Takes the relay's answer to the count `id`.
    func takeCount(_ id: String, _ result: CountResult) {
        guard counts[id] != nil else {
            log.debug("Ignored a count for \(redacted: id), which isn't waiting for one")
            return
        }
        log.debug("\(redacted: url.absoluteString) answered the count \(redacted: id)")
        finishCount(id, with: .success(result))
    }

    /// Ends the count `id`, which the relay closed, as one it doesn't take, and returns whether `id` was a count
    /// waiting for an answer.
    func closeCount(_ id: String, reason: RelayReason) -> Bool {
        guard counts[id] != nil else { return false }
        log.warning("\(redacted: url.absoluteString) closed the count \(redacted: id): \(public: reason)")
        finishCount(id, with: .failure(.unsupportedByRelay(nip: 45)))
        return true
    }

    /// Ends the count `id` with `result`, if it's still waiting: once only, whichever of the answer, its timer and the
    /// task's cancellation comes first.
    func finishCount(_ id: String, with result: Result<CountResult, NostrError>) {
        guard let pending = counts.removeValue(forKey: id) else { return }
        pending.timer.cancel()
        switch result {
        case .failure(.noRelayAnswered):
            log.warning("\(redacted: url.absoluteString) didn't answer the count \(redacted: id) in time")
        case .failure(.cancelled):
            log.debug("Stopped the count \(redacted: id): its task was cancelled")
        case .success, .failure:
            break
        }
        pending.continuation.resume(returning: result)
    }
}
