import Foundation
import NamusKitCore

// Choosing what goes next, sending it through its route, recording what came of it, and timing what comes due.
extension Outbox {
    // MARK: Sending

    /// The item an outbox is about to send, with why and how urgently.
    private struct Candidate: Sendable {
        let key: Key
        let reason: SendReason
        let priority: Priority
        let sequence: UInt64

        /// Whether this goes before `other`: more urgent, or as urgent and added earlier.
        func precedes(_ other: Candidate) -> Bool {
            if priority != other.priority {
                return priority > other.priority
            }
            if sequence != other.sequence {
                return sequence < other.sequence
            }
            return (key.destination, key.id) < (other.key.destination, other.key.id)
        }
    }

    /// What one try at sending an item came to.
    private struct AttemptReport {
        /// The transport that accepted the item, by its index.
        var acceptedBy: Int?
        /// Whether a transport refused it.
        var wasRefused = false
        /// Whether a transport couldn't send it just then, or didn't answer in time.
        var wasUnavailable = false
        /// Whether a transport said it's rate limited.
        var wasRateLimited = false
        /// Whether any transport was asked to send it.
        var hasSent = false
        /// Whether the try stopped because the item left the outbox, or its task was cancelled.
        var isAbandoned = false

        /// Whether the try counts towards the policy's most attempts: the transports refused the item, and none of
        /// them was only unable to send it at the time.
        var countsAsRefusal: Bool {
            wasRefused && !wasUnavailable && !wasRateLimited
        }
    }

    /// Fails what has expired, starts a send for each destination that has an item due and no send under way, the
    /// most urgent first, and sets the timer for when something is next due.
    func step() {
        guard isRunning else { return }
        let date = now()
        let mark = stopwatch.elapsed
        expireEntries(at: date)

        var heads: [String: Candidate] = [:]
        for (key, entry) in entries where inFlight[key.destination] == nil {
            guard let reason = entry.sendReason(at: date, policy: policy), isRoutable(reason) else { continue }
            if let retryMark = entry.retryMark, retryMark > mark { continue }
            let candidate = Candidate(
                key: key,
                reason: reason,
                priority: entry.priority(for: reason),
                sequence: entry.sequence
            )
            if let head = heads[key.destination], head.precedes(candidate) { continue }
            heads[key.destination] = candidate
        }

        for candidate in heads.values.sorted(by: { $0.precedes($1) }) {
            startSend(candidate, at: mark)
        }
        scheduleWake(date: date, mark: mark)
    }

    /// Starts a task that tries to send `candidate`'s item through its route.
    private func startSend(_ candidate: Candidate, at mark: Duration) {
        lastSendID &+= 1
        let sendID = lastSendID
        entries[candidate.key]?.sendID = sendID
        inFlight[candidate.key.destination] = sendID
        let route = transportIndices(for: candidate.reason).filter { index in
            pausedUntil[index].map { $0 <= mark } ?? true
        }
        switch candidate.reason {
        case .first:
            break
        case .fallback:
            log.notice("""
                No receipt for \(redacted: candidate.key.id) for \(redacted: candidate.key.destination) from the \
                link that took it: falling back to a transport that keeps it
                """)
        case .redelivery:
            log.notice("""
                No receipt for \(redacted: candidate.key.id) for \(redacted: candidate.key.destination) for long: \
                sending it once more
                """)
        case .resend:
            log.debug("""
                Sending \(redacted: candidate.key.id) for \(redacted: candidate.key.destination) again, as asked
                """)
        }
        sendTasks[sendID] = Task { [weak self] in
            await self?.attempt(sendID: sendID, candidate: candidate, route: route)
        }
    }

    /// Offers the item to each transport of `route` in turn until one accepts it, then records what came of it.
    private func attempt(sendID: UInt64, candidate: Candidate, route: [Int]) async {
        let key = candidate.key
        var report = AttemptReport()
        for index in route {
            guard var item = currentItem(key, sendID: sendID) else {
                report.isAbandoned = true
                break
            }
            item.priority = candidate.priority
            let transport = transports[index]
            guard await transport.canCarry(item) else { continue }
            guard currentItem(key, sendID: sendID) != nil else {
                report.isAbandoned = true
                break
            }
            // Another send may have found it rate limited meanwhile.
            if let pause = pausedUntil[index], pause > stopwatch.elapsed { continue }
            noteSending(key)
            let transportName = transportNames[index]
            log.debug("Sending \(redacted: key.id) for \(redacted: key.destination) by \(public: transportName)")
            report.hasSent = true
            switch await send(item, by: index) {
            case .accepted:
                report.acceptedBy = index
            case .refused:
                report.wasRefused = true
                log.warning("\(public: transportName) refused \(redacted: key.id) for \(redacted: key.destination)")
            case .unavailable:
                report.wasUnavailable = true
                log.debug("\(public: transportName) couldn't send \(redacted: key.id) now")
            case .rateLimited(let retryAfter):
                report.wasRateLimited = true
                pause(index, for: retryAfter, at: stopwatch.elapsed)
            }
            if report.acceptedBy != nil { break }
        }
        finish(sendID: sendID, key: key, reason: candidate.reason, report: report)
    }

    /// Hands `item` to the transport at `index`, and cancels the send when it runs past the policy's time limit.
    ///
    /// A send cancelled that way is ``SendOutcome/unavailable``, unless the transport took the item or is rate
    /// limited.
    private func send(_ item: Item, by index: Int) async -> SendOutcome {
        let transport = transports[index]
        guard let timeout = policy.sendTimeout else {
            return await transport.send(item)
        }
        let deadline = stopwatch.elapsed + max(.zero, timeout)
        let stopwatch = self.stopwatch
        let (outcome, timedOut) = await withTaskGroup(
            of: SendOutcome?.self,
            returning: (SendOutcome, Bool).self
        ) { group in
            group.addTask { await transport.send(item) }
            group.addTask {
                try? await stopwatch.sleep(until: deadline)
                return nil
            }
            var timedOut = false
            while let result = await group.next() {
                if let outcome = result {
                    group.cancelAll()
                    return (outcome, timedOut)
                }
                if !Task.isCancelled {
                    timedOut = true
                }
                group.cancelAll()
            }
            return (SendOutcome.unavailable, timedOut)
        }
        guard timedOut else { return outcome }
        log.warning("\(public: transportNames[index]) didn't answer within \(timeout)")
        return outcome == .refused ? .unavailable : outcome
    }

    /// The item under `key` while the send `sendID` is still its send and hasn't been cancelled.
    private func currentItem(_ key: Key, sendID: UInt64) -> Item? {
        guard !Task.isCancelled, let entry = entries[key], entry.sendID == sendID else { return nil }
        return entry.item
    }

    /// Records that `key`'s item is being handed to a transport, the first time it is.
    private func noteSending(_ key: Key) {
        guard var entry = entries[key], entry.state == .queued else { return }
        entry.state = .sending
        entries[key] = entry
        save(entry)
        publish(update(key, .sending))
    }

    /// Records what a try at sending came to: the item accepted, or when it's tried again, or that it failed.
    private func finish(sendID: UInt64, key: Key, reason: SendReason, report: AttemptReport) {
        sendTasks[sendID] = nil
        if inFlight[key.destination] == sendID {
            inFlight[key.destination] = nil
        }
        defer { step() }
        guard var entry = entries[key], entry.sendID == sendID else { return }
        entry.sendID = nil
        let isResendRequestedDuringSend = entry.isResendRequestedDuringSend
        entry.isResendRequestedDuringSend = false
        if let index = report.acceptedBy {
            let wasAccepted = entry.state == .accepted
            accept(&entry, by: index, for: reason, at: now())
            if isResendRequestedDuringSend {
                // The copy that went may carry what the request replaces: another goes.
                entry.isResendRequested = true
            }
            entries[key] = entry
            save(entry)
            log.info("\(public: transportNames[index]) accepted \(redacted: key.id) for \(redacted: key.destination)")
            if !wasAccepted {
                publish(update(key, .accepted))
            }
        } else if !takeOutIfReplaced(entry) {
            scheduleNextTry(of: entry, sentFor: reason, after: report)
        }
    }

    /// Records a try that no transport accepted: the item fails once the transports have refused it the most times
    /// the policy allows, and is otherwise tried again after a wait.
    private func scheduleNextTry(of entry: Entry, sentFor reason: SendReason, after report: AttemptReport) {
        var entry = entry
        let key = entry.key
        let mark = stopwatch.elapsed
        let wasResendRequested = entry.isResendRequested
        if entry.state != .accepted {
            // Its next send is a first one, which goes as it is now.
            entry.isResendRequested = false
        }
        if report.countsAsRefusal {
            entry.attempts += 1
            entries[key] = entry
            if reason == .first, entry.attempts >= max(1, policy.maximumAttempts) {
                fail(key, .refused)
                return
            }
            let delay = retryDelay(beforeRetry: entry.attempts + entry.missedTries)
            entry.retryMark = mark + delay
            entry.isBackingOffAfterRefusal = true
            entries[key] = entry
            save(entry)
            log.debug("""
                Trying \(redacted: key.id) for \(redacted: key.destination) again in \(delay), after \(entry.attempts) \
                refusal(s)
                """)
            return
        }
        // No transport could carry it or send it just then, or the try stopped early: wait, and look again.
        entry.missedTries += 1
        entry.retryMark = nextTryMark(for: reason, after: mark, retry: entry.attempts + entry.missedTries)
        entry.isBackingOffAfterRefusal = false
        entries[key] = entry
        if wasResendRequested != entry.isResendRequested {
            save(entry)
        }
        if !report.hasSent, !report.isAbandoned {
            log.debug("No transport can carry \(redacted: key.id) for \(redacted: key.destination) now")
        }
        if let retryMark = entry.retryMark {
            log.debug("Trying \(redacted: key.id) for \(redacted: key.destination) again in \(retryMark - mark)")
        }
    }

    /// Records that the transport at `index` accepted the item `entry` holds, sent for `reason`.
    private func accept(_ entry: inout Entry, by index: Int, for reason: SendReason, at date: Date) {
        entry.attempts = 0
        entry.missedTries = 0
        entry.retryMark = nil
        entry.isBackingOffAfterRefusal = false
        entry.state = max(entry.state, .accepted)
        if reason == .resend {
            entry.isResendRequested = false
        }
        guard keepsAccepted[index] else {
            // A direct link: wait for the delivery receipt, and fall back if it doesn't come.
            entry.handedOverAt = date
            return
        }
        if reason == .redelivery {
            entry.isRedelivered = true
        } else {
            entry.heldSince = date
            entry.handedOverAt = nil
            if reason == .resend {
                entry.isRedelivered = false
            }
        }
    }

    /// The indices of the transports an item sent for `reason` may go by: all of them for a first send or one asked
    /// for, those that keep what they accept to back up a direct link or to redeliver.
    private func transportIndices(for reason: SendReason) -> [Int] {
        switch reason {
        case .first, .resend: Array(transports.indices)
        case .fallback, .redelivery: transports.indices.filter { keepsAccepted[$0] }
        }
    }

    /// Whether an item sent for `reason` has a transport to go by: a fallback or a redelivery needs one that keeps
    /// what it accepts. Without one, a direct link's items wait for their receipts, or for ``resend(to:)``.
    private func isRoutable(_ reason: SendReason) -> Bool {
        switch reason {
        case .first, .resend: true
        case .fallback, .redelivery: canFallBack
        }
    }

    /// When to try again an item sent for `reason` that no transport took, for retry number `retry`: after the
    /// backoff, or sooner when a rate-limited transport it may go by is free again, or only then when every one is
    /// rate limited.
    private func nextTryMark(for reason: SendReason, after mark: Duration, retry: Int) -> Duration {
        let backoffMark = mark + retryDelay(beforeRetry: retry)
        let indices = transportIndices(for: reason)
        let pauses = indices.compactMap { pausedUntil[$0] }.filter { $0 > mark }
        guard let earliest = pauses.min() else { return backoffMark }
        return pauses.count == indices.count ? earliest : min(backoffMark, earliest)
    }

    /// Leaves the transport at `index` alone for `retryAfter`, or the backoff's first wait when that's nil.
    private func pause(_ index: Int, for retryAfter: Duration?, at mark: Duration) {
        let wait = max(.zero, retryAfter ?? policy.backoff.initialDelay)
        pausedUntil[index] = max(pausedUntil[index] ?? mark, mark + wait)
        log.warning("\(public: transportNames[index]) is rate limited for \(wait)")
    }

    /// The wait before retry number `retry` of an item, never shorter than a millisecond, so an item that no
    /// transport can carry is never tried in a tight loop.
    private func retryDelay(beforeRetry retry: Int) -> Duration {
        max(.milliseconds(1), policy.backoff.delay(afterFailures: retry, randomUnit: randomUnit()))
    }

    // MARK: Deadlines

    /// Fails every item that wasn't delivered by its deadline.
    private func expireEntries(at date: Date) {
        for (key, entry) in entries where date >= entry.deadline(lifetime: policy.lifetime) {
            fail(key, .expired)
        }
    }

    /// Sets the timer for the next moment something is due: a deadline, a retry, a fallback or a redelivery.
    private func scheduleWake(date: Date, mark: Duration) {
        var next: Duration?
        func consider(_ candidate: Duration) {
            next = min(next ?? candidate, candidate)
        }
        func markOf(_ due: Date) -> Duration {
            mark + .seconds(max(0, due.timeIntervalSince(date)))
        }
        for entry in entries.values {
            consider(markOf(entry.deadline(lifetime: policy.lifetime)))
            guard entry.sendID == nil else { continue }
            if let retryMark = entry.retryMark, retryMark > mark {
                consider(retryMark)
            }
            if canFallBack, let due = entry.dueDate(policy: policy), due > date {
                consider(markOf(due))
            }
        }
        schedule(at: next)
    }

    /// Runs ``step()`` at `mark`, in place of any timer set before; nil sets none.
    func schedule(at mark: Duration?) {
        guard mark != timerMark else { return }
        timer?.cancel()
        timerMark = mark
        guard let mark else {
            timer = nil
            return
        }
        timer = Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(until: mark)
            } catch {
                return
            }
            await self?.timerFired(at: mark)
        }
    }

    private func timerFired(at mark: Duration) {
        guard timerMark == mark else { return }
        timer = nil
        timerMark = nil
        step()
    }
}
