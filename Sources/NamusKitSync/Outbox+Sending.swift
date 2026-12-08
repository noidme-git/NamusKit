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
        let addedAt: Date
        let sequence: UInt64

        /// Whether this goes before `other`: more urgent, or as urgent and added earlier.
        func precedes(_ other: Candidate) -> Bool {
            if priority != other.priority {
                return priority > other.priority
            }
            if addedAt != other.addedAt {
                return addedAt < other.addedAt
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
        /// Whether a transport said it's rate limited.
        var wasRateLimited = false
        /// Whether any transport was asked to send it.
        var hasSent = false
        /// Whether the try stopped because the item left the outbox, or its task was cancelled.
        var isAbandoned = false
    }

    /// Fails what has expired, starts a send for each destination that has an item due and no send under way, the
    /// most urgent first while the budget lasts, and sets the timer for when something is next due.
    func step() {
        guard isRunning else { return }
        let date = now()
        let mark = timeline.now
        expireEntries(at: date)

        var heads: [String: Candidate] = [:]
        for (key, entry) in entries where inFlight[key.destination] == nil {
            guard let reason = entry.sendReason(at: date, policy: policy), isRoutable(reason) else { continue }
            if let retryMark = entry.retryMark, retryMark > mark { continue }
            let candidate = Candidate(
                key: key,
                reason: reason,
                priority: entry.priority(for: reason),
                addedAt: entry.addedAt,
                sequence: entry.sequence
            )
            if let head = heads[key.destination], head.precedes(candidate) { continue }
            heads[key.destination] = candidate
        }

        var blocked: Candidate?
        for candidate in heads.values.sorted(by: { $0.precedes($1) }) {
            if bucket != nil, bucket?.take(for: candidate.priority, at: mark) != true {
                blocked = candidate
                break
            }
            startSend(candidate, at: mark)
        }
        scheduleWake(date: date, mark: mark, blocked: blocked)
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
        sendTasks[sendID] = Task { [weak self] in
            await self?.attempt(sendID: sendID, key: candidate.key, reason: candidate.reason, route: route)
        }
    }

    /// Offers the item to each transport of `route` in turn until one accepts it, then records what came of it.
    private func attempt(sendID: UInt64, key: Key, reason: SendReason, route: [Int]) async {
        var report = AttemptReport()
        for index in route {
            guard let item = currentItem(key, sendID: sendID) else {
                report.isAbandoned = true
                break
            }
            let transport = transports[index]
            guard await transport.canCarry(item) else { continue }
            guard currentItem(key, sendID: sendID) != nil else {
                report.isAbandoned = true
                break
            }
            // Another send may have found it rate limited meanwhile.
            if let pause = pausedUntil[index], pause > timeline.now { continue }
            noteSending(key)
            let transportName = transportNames[index]
            log?.debug("Sending \(redacted: key.id) for \(redacted: key.destination) by \(public: transportName)")
            report.hasSent = true
            switch await transport.send(item) {
            case .accepted:
                report.acceptedBy = index
            case .refused:
                report.wasRefused = true
                log?.debug("\(public: transportNames[index]) refused \(redacted: key.id)")
            case .rateLimited(let retryAfter):
                report.wasRateLimited = true
                pause(index, for: retryAfter, at: timeline.now)
            }
            if report.acceptedBy != nil { break }
        }
        finish(sendID: sendID, key: key, reason: reason, report: report)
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
        let mark = timeline.now
        if !report.hasSent {
            bucket?.giveBack(at: mark)
        }
        guard var entry = entries[key], entry.sendID == sendID else {
            step()
            return
        }
        entry.sendID = nil
        if let index = report.acceptedBy {
            let wasAccepted = entry.state == .accepted
            accept(&entry, by: index, for: reason, at: now())
            entries[key] = entry
            save(entry)
            log?.debug("\(public: transportNames[index]) accepted \(redacted: key.id) for \(redacted: key.destination)")
            if !wasAccepted {
                publish(update(key, .accepted))
            }
        } else if report.wasRefused {
            entry.attempts += 1
            if reason == .first, entry.attempts >= max(1, policy.maximumAttempts) {
                entries[key] = entry
                fail(key, .refused)
            } else {
                entry.retryMark = mark + retryDelay(beforeRetry: entry.attempts + entry.routeWaits)
                entries[key] = entry
                save(entry)
            }
        } else if report.wasRateLimited {
            entry.retryMark = earliestPauseEnd(for: reason, after: mark)
                ?? mark + retryDelay(beforeRetry: entry.attempts + entry.routeWaits + 1)
            entries[key] = entry
        } else {
            // No transport could carry it, or the try stopped early: wait, and look again.
            entry.routeWaits += 1
            let backoffMark = mark + retryDelay(beforeRetry: entry.attempts + entry.routeWaits)
            entry.retryMark = min(backoffMark, earliestPauseEnd(for: reason, after: mark) ?? backoffMark)
            entries[key] = entry
            if !report.isAbandoned {
                log?.debug("No transport can carry \(redacted: key.id) for \(redacted: key.destination) now")
            }
        }
        step()
    }

    /// Records that the transport at `index` accepted the item `entry` holds, sent for `reason`.
    private func accept(_ entry: inout Entry, by index: Int, for reason: SendReason, at date: Date) {
        entry.attempts = 0
        entry.routeWaits = 0
        entry.retryMark = nil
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

    /// When the first rate-limited transport an item sent for `reason` may go by is free again, if one is.
    private func earliestPauseEnd(for reason: SendReason, after mark: Duration) -> Duration? {
        transportIndices(for: reason).compactMap { pausedUntil[$0] }.filter { $0 > mark }.min()
    }

    /// Leaves the transport at `index` alone for `retryAfter`, and empties the budget.
    private func pause(_ index: Int, for retryAfter: Duration?, at mark: Duration) {
        let wait = max(.zero, retryAfter ?? policy.backoff.initialDelay)
        pausedUntil[index] = max(pausedUntil[index] ?? mark, mark + wait)
        bucket?.empty(at: mark)
        log?.notice("\(public: transportNames[index]) is rate limited for \(wait)")
    }

    /// The wait before retry number `retry` of an item, never shorter than a millisecond, so an item that no
    /// transport can carry is never tried in a tight loop.
    private func retryDelay(beforeRetry retry: Int) -> Duration {
        max(.milliseconds(1), policy.backoff.delay(beforeRetry: retry, randomUnit: Double.random(in: 0..<1)))
    }

    // MARK: Deadlines

    /// Fails every item that wasn't delivered by its deadline.
    private func expireEntries(at date: Date) {
        for (key, entry) in entries where date >= entry.deadline(expiry: policy.expiry) {
            fail(key, .expired)
        }
    }

    /// Sets the timer for the next moment something is due: a deadline, a retry, a fallback or a redelivery, or a
    /// send the budget held back.
    private func scheduleWake(date: Date, mark: Duration, blocked: Candidate?) {
        var next: Duration?
        func consider(_ candidate: Duration) {
            next = min(next ?? candidate, candidate)
        }
        func markOf(_ due: Date) -> Duration {
            mark + .seconds(max(0, due.timeIntervalSince(date)))
        }
        for entry in entries.values {
            consider(markOf(entry.deadline(expiry: policy.expiry)))
            guard entry.sendID == nil else { continue }
            if let retryMark = entry.retryMark, retryMark > mark {
                consider(retryMark)
            }
            if canFallBack, let due = entry.dueDate(policy: policy), due > date {
                consider(markOf(due))
            }
        }
        if let blocked, let bucket {
            consider(bucket.nextSend(for: blocked.priority, at: mark))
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
        timer = Task { [weak self, timeline] in
            do {
                try await timeline.sleep(until: mark)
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

    // MARK: Testing

    /// Runs what's due now and waits for every send it starts, until nothing more is due: for tests that move a clock
    /// and then check what the outbox did. Never call it while a transport holds a send back.
    func settle() async {
        while true {
            step()
            let running = Array(sendTasks.values)
            guard !running.isEmpty else { return }
            for task in running {
                await task.value
            }
        }
    }
}
