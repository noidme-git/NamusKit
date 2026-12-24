import Foundation
import NamusKitCore

// The read and what it runs on its own: following the service's stream, reading again after a wait, removing posts
// as they expire, and handing the snapshot on.
extension AreaFeed {
    /// Whether the feed waits to read again by itself; false once a read has failed for good. For tests.
    var isWaitingToReadAgain: Bool {
        tasks.task(for: .resubscribe) != nil
    }

    // MARK: Reading

    /// Opens a read of the cover with the query, replacing the one before it, and hands its updates on.
    func read() {
        tasks.cancel(.resubscribe)
        let service = service
        let cover = cover
        let query = query
        tasks.run(.read, Task { [weak self] in
            let updates: AsyncStream<AreaPost<Body>.Update>
            do throws(AreaPostError) {
                updates = try await service.updates(in: cover, matching: query)
            } catch {
                await self?.readFailed(error)
                return
            }
            var ending: AreaPostError?
            for await update in updates {
                if case .ended(let error) = update {
                    ending = error
                    break
                }
                await self?.handle(update)
            }
            await self?.readEnded(ending)
        })
    }

    /// Applies an update of the read running now; one that comes after that read was replaced or stopped is dropped.
    private func handle(_ update: AreaPost<Body>.Update) {
        guard !Task.isCancelled else {
            log.debug("An update came after its read ended: it's dropped")
            return
        }
        switch update {
        case .post(let post) where excludes(post):
            break
        case .post, .deletion:
            if state.apply(update, at: now()) {
                publish()
            }
        case .endOfStoredPosts(isComplete: true):
            phase = .live
            failures = 0
            log.debug("The stored posts ended: live with \(state.posts.count) posts")
            publish()
        case .endOfStoredPosts(isComplete: false):
            phase = .connecting
            let wait = readAgain(after: nil)
            log.warning("No source answered: connecting, and reading again in \(wait)")
            publish()
        case .ended:
            break
        }
    }

    /// Goes on from the end of the read running now: with no error, it connects again after a wait; with one, the
    /// read has failed.
    private func readEnded(_ error: AreaPostError?) {
        guard !Task.isCancelled else { return }
        if let error {
            readFailed(error)
            return
        }
        phase = .connecting
        let wait = readAgain(after: nil)
        log.warning("The read ended: connecting, and reading again in \(wait)")
        publish()
    }

    /// Shows that the read running now failed, and reads again after a wait unless it failed for good: the backend
    /// doesn't do it, or answered in a way that can't be read, and trying again would fail the same way.
    private func readFailed(_ error: AreaPostError) {
        guard !Task.isCancelled else { return }
        phase = .unavailable(error)
        switch error {
        case .unsupported, .malformed:
            log.error("Couldn't read: \(error), for good")
        default:
            let wait = readAgain(after: error)
            log.warning("Couldn't read: \(error); reading again in \(wait)")
        }
        publish()
    }

    /// Reads again once a wait has passed, which grows with each failure in a row and is at least what a backend
    /// asked for.
    ///
    /// - Returns: The wait.
    private func readAgain(after error: AreaPostError?) -> Duration {
        failures += 1
        var wait = backoff.delay(afterFailures: failures, randomUnit: Double.random(in: 0..<1))
        if case .rateLimited(let retryAfter?) = error {
            wait = max(wait, retryAfter)
        }
        let deadline = stopwatch.elapsed + wait
        let stopwatch = stopwatch
        tasks.run(.resubscribe, Task { [weak self] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            await self?.resubscribe()
        })
        return wait
    }

    /// Reads again, once the wait has passed, unless the timer was replaced or cancelled meanwhile.
    private func resubscribe() {
        guard !Task.isCancelled else { return }
        tasks.finish(.resubscribe)
        log.debug("Reading again")
        read()
    }

    /// Whether the app leaves `post` out.
    func excludes(_ post: AreaPost<Body>) -> Bool {
        guard excluding(post) else { return false }
        log.debug("Left out a post the app excludes")
        return true
    }

    // MARK: Expiry

    /// Removes the posts expired by now.
    ///
    /// - Returns: How many posts it removed.
    func removeExpired() -> Int {
        let count = state.posts.count
        guard state.advance(to: now()) else { return 0 }
        return count - state.posts.count
    }

    /// While started, waits on the clock until the first post there expires, unless the timer already waits for that
    /// date; with none to expire, ends the timer.
    private func watchExpiry() {
        guard isStarted, let next = state.nextExpirationDate else {
            tasks.cancel(.expiry)
            expiryDate = nil
            return
        }
        guard next != expiryDate else { return }
        expiryDate = next
        let deadline = stopwatch.elapsed + .seconds(next.timeIntervalSince(now()))
        let stopwatch = stopwatch
        tasks.run(.expiry, Task { [weak self] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            await self?.expiryDue()
        })
    }

    /// Removes the posts expired by now, once the timer's date has come, and waits for the next.
    private func expiryDue() {
        guard !Task.isCancelled else { return }
        tasks.finish(.expiry)
        expiryDate = nil
        let expired = removeExpired()
        log.debug("\(expired) posts expired")
        publish()
    }

    // MARK: Publishing

    /// Hands the snapshot to its readers, where the broadcast drops one equal to the last, and waits for the next post
    /// to expire.
    func publish() {
        broadcast.publish(Snapshot(posts: state.posts, phase: phase, hasOlder: hasOlder))
        watchExpiry()
    }
}
