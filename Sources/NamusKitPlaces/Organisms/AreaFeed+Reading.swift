import Foundation
import NamusKitCore

// The read and what it runs on its own: following the service's stream, reading again after a wait, removing posts
// as they expire, and handing the snapshot on.
extension AreaFeed {
    /// Whether the feed waits to read again by itself, the read running now counted; false once a read has failed for
    /// good.
    var isWaitingToReadAgain: Bool {
        tasks.task(for: .resubscribe) != nil
    }

    // MARK: Reading

    /// Opens a read of the cover with the query, replacing the one before it, and hands its updates on.
    func read() {
        tasks.cancel(.resubscribe)
        liveSince = nil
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
            liveSince = stopwatch.elapsed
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

    /// Shows that the read running now failed, and reads again after a wait, unless it failed for good: then no wait
    /// is left running, not even one that an earlier end of the same read began.
    private func readFailed(_ error: AreaPostError) {
        guard !Task.isCancelled else { return }
        phase = .unavailable(error)
        if Self.isFinal(error) {
            tasks.cancel(.resubscribe)
            log.error("Couldn't read: \(error), for good")
        } else {
            let wait = readAgain(after: error)
            log.warning("Couldn't read: \(error); reading again in \(wait)")
        }
        publish()
    }

    /// Whether a read or a page that failed with `error` would fail the same way if asked for again: the backend
    /// doesn't do it, or answered in a way that can't be read.
    static func isFinal(_ error: AreaPostError) -> Bool {
        switch error {
        case .unsupported, .malformed:
            true
        case .invalid, .refused, .limitReached, .rateLimited, .unauthorized, .unavailable, .copiesPending, .tooLarge:
            false
        }
    }

    /// Reads again once a wait has passed, counting each read once. The wait grows with each failure in a row, and is
    /// at least what a backend asked for, up to the backoff's longest wait: a backend's hint never holds the feed back
    /// longer.
    ///
    /// A read that held live for the backoff's longest wait starts the count again; one that ended sooner, live or
    /// not, is one more failure in a row, so a backend that ends each read soon after it goes live is read again at
    /// the backoff's pace, not at its first wait each time. A read whose wait already runs, as when no source answered
    /// and then its stream ended, was counted as the wait began: the wait stays, unless the backend now asks for a
    /// longer one.
    ///
    /// - Returns: The wait left before the feed reads again.
    private func readAgain(after error: AreaPostError?) -> Duration {
        let now = stopwatch.elapsed
        var asked = Duration.zero
        if case .rateLimited(let retryAfter?) = error {
            asked = min(retryAfter, backoff.maximumDelay)
        }
        if isWaitingToReadAgain {
            guard now + asked > readAgainDeadline else { return readAgainDeadline - now }
            waitToReadAgain(until: now + asked)
            return asked
        }
        let held = liveSince.map { now - $0 >= backoff.maximumDelay } ?? false
        liveSince = nil
        failures = held ? 1 : failures + 1
        let wait = max(backoff.delay(afterFailures: failures, randomUnit: randomUnit()), asked)
        waitToReadAgain(until: now + wait)
        return wait
    }

    /// Reads again once the stopwatch reaches `deadline`, in place of any wait that runs.
    private func waitToReadAgain(until deadline: Duration) {
        readAgainDeadline = deadline
        let stopwatch = stopwatch
        tasks.run(.resubscribe, Task { [weak self] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            await self?.resubscribe()
        })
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

    /// While started, waits on the clock until the first post there expires, or a day at most, unless the timer
    /// already waits for that date; with none to expire, ends the timer.
    private func watchExpiry() {
        guard isStarted, let next = state.nextExpirationDate else {
            tasks.cancel(.expiry)
            expiryDate = nil
            return
        }
        guard next != expiryDate else { return }
        expiryDate = next
        let deadline = stopwatch.elapsed + Self.expiryWait(until: next, from: now())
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
        if expired > 0 {
            log.debug("\(expired) posts expired")
        } else {
            log.debug("No post has expired yet: waiting again")
        }
        publish()
    }

    /// The longest the expiry timer waits at once, in seconds: a post that expires later is looked at again then, so
    /// no date a backend gives, however far off, overflows the clock.
    private static var longestExpiryWait: TimeInterval {
        86_400
    }

    /// How long the expiry timer waits for `date`, from `now`: no time for a date that has passed, and at most
    /// `longestExpiryWait`, for a date far off or one that isn't a number.
    private static func expiryWait(until date: Date, from now: Date) -> Duration {
        let seconds = date.timeIntervalSince(now)
        return .seconds(seconds < longestExpiryWait ? max(0, seconds) : longestExpiryWait)
    }

    // MARK: Publishing

    /// Hands the snapshot to its readers, where the broadcast drops one equal to the last, and waits for the next post
    /// to expire.
    func publish() {
        broadcast.publish(Snapshot(posts: state.posts, phase: phase, hasOlder: hasOlder))
        watchExpiry()
    }
}
