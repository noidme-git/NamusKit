import Foundation
import NamusKitCore

/// Takes alerts to their recipients through the app's sender: one at a time for each recipient, in the order they were
/// raised, everyone at once, and tries each that fails again as the retry policy says.
///
/// It works through an ``AlertQueue`` and reports every step of every alert, so nothing fails silently: the alert's
/// owner shows it and saves the queue, to pick up where it was at the next launch.
@MainActor
final class AlertCourier {
    /// A step in an alert's way to one recipient.
    struct Report: Sendable, Hashable {
        /// Who the alert is for.
        let recipient: Recipient
        /// The alert.
        let alert: SafetyAlert
        /// Where it stands now.
        let status: Incident.DeliveryStatus
    }

    /// The alerts on their way, which the owner saves.
    private(set) var queue: AlertQueue
    /// When an alert that didn't go is tried again. A change applies from the next failure.
    var retry: SafetyAlert.RetryPolicy
    /// Hears each step of each alert, in order, on the main actor.
    var onReport: (Report) -> Void = { _ in }

    private let sender: any AlertSender
    private let stopwatch: Stopwatch
    private let now: @Sendable () -> Date
    private let randomUnit: @Sendable () -> Double
    private let log: Log
    /// The work under way for each recipient with alerts waiting.
    private var workers: [Recipient: Worker] = [:]
    private var lastWorkerID = 0

    /// Where the work for one recipient stands.
    private enum WorkerStep {
        /// About to try the first alert in the line.
        case starting
        /// The first alert in the line is with the sender now.
        case sending
        /// The first alert in the line failed, and waits to be tried again.
        case waitingToRetry
    }

    /// The work of taking one recipient's alerts to them.
    private struct Worker {
        let id: Int
        let task: Task<Void, Never>
        var step = WorkerStep.starting
    }

    /// Creates a courier, which sends nothing until it's asked to or resumed.
    ///
    /// - Parameters:
    ///   - queue: The alerts on their way, as saved before; none by default.
    ///   - sender: The app's way of sending.
    ///   - retry: When an alert that didn't go is tried again.
    ///   - stopwatch: Times the waits between tries.
    ///   - now: The date of each step.
    ///   - randomUnit: A random number from 0 up to 1 for each wait's jitter; the system's by default.
    ///   - log: Where each step is written, under the caller's category.
    init(
        queue: AlertQueue = AlertQueue(),
        sender: any AlertSender,
        retry: SafetyAlert.RetryPolicy,
        stopwatch: Stopwatch,
        now: @escaping @Sendable () -> Date,
        randomUnit: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) },
        log: Log
    ) {
        self.queue = queue
        self.sender = sender
        self.retry = retry
        self.stopwatch = stopwatch
        self.now = now
        self.randomUnit = randomUnit
        self.log = log
    }

    /// Whether nothing is on its way.
    var isIdle: Bool {
        queue.isEmpty
    }

    /// Sends `alert` to each of `recipients`, after what's already on its way to them, and takes out of their lines
    /// what it makes out of date. The first alert of an incident doesn't wait for a retry ahead of it: what's ahead
    /// is tried again at once.
    func send(_ alert: SafetyAlert, to recipients: [Recipient]) {
        let kind = alert.kind.rawValue
        log.debug("Queued \(public: kind) \(redacted: alert.id) for \(recipients.count) recipient(s)")
        for recipient in recipients {
            let step = workers[recipient]?.step
            let previousHead = queue.head(for: recipient)?.alert.id
            let removed = queue.add(alert, for: recipient, keepingHead: step == .sending)
            if !removed.isEmpty {
                log.debug("Dropped \(removed.count) alert(s) to \(redacted: recipient.id) that are out of date now")
            }
            let head = queue.head(for: recipient)
            if head?.alert.id == alert.id {
                onReport(Report(recipient: recipient, alert: alert, status: .waiting))
            }
            if step == nil {
                startWorker(for: recipient)
            } else if step != .sending, head?.alert.id != previousHead {
                // What was about to go, or waiting to be tried again, was taken out: start on the new first alert.
                startWorker(for: recipient)
            } else if step == .waitingToRetry, alert.kind.opensIncident {
                log.debug("Trying what's ahead of \(public: kind) to \(redacted: recipient.id) now, without waiting")
                startWorker(for: recipient)
            }
        }
    }

    /// Picks up the alerts on their way, as after a launch: each line that can move starts moving.
    func resume() {
        let recipients = queue.recipients.sorted { $0.id < $1.id }
        guard !recipients.isEmpty else { return }
        log.notice("Resumed \(queue.count) alert(s) on their way to \(recipients.count) recipient(s)")
        for recipient in recipients where workers[recipient] == nil {
            if let head = queue.head(for: recipient), !head.isGivenUp {
                onReport(Report(recipient: recipient, alert: head.alert, status: .waiting))
            }
            startWorker(for: recipient)
        }
    }

    /// Tries again now every alert waiting to be tried again, and every alert the courier gave up on, from the first
    /// try, as from a Try Again button.
    ///
    /// - Returns: How many alerts are tried again.
    @discardableResult
    func retryNow() -> Int {
        let revived = Set(queue.revive())
        let waiting = workers.filter { $0.value.step == .waitingToRetry }.keys
        let recipients = revived.union(waiting).sorted { $0.id < $1.id }
        for recipient in recipients {
            if let head = queue.head(for: recipient) {
                onReport(Report(recipient: recipient, alert: head.alert, status: .waiting))
            }
            startWorker(for: recipient)
        }
        return recipients.count
    }

    /// Stops all work, sends under way included, and keeps the alerts on their way.
    func stop() {
        for worker in workers.values {
            worker.task.cancel()
        }
        workers = [:]
    }

    /// Stops all work and forgets every alert on its way, without sending them.
    func removeAll() {
        stop()
        queue.removeAll()
    }

    /// Stops all work and takes `queue` as the alerts on their way, as kept at an earlier launch: ``resume()`` sends
    /// them.
    func restore(_ queue: AlertQueue) {
        stop()
        self.queue = queue
    }

    // MARK: Work

    private func startWorker(for recipient: Recipient) {
        workers[recipient]?.task.cancel()
        lastWorkerID += 1
        let id = lastWorkerID
        let task = Task { [weak self] in
            guard let self else { return }
            await work(for: recipient, id: id)
        }
        workers[recipient] = Worker(id: id, task: task)
    }

    private func isCurrent(_ id: Int, for recipient: Recipient) -> Bool {
        workers[recipient]?.id == id
    }

    /// Sends `recipient`'s alerts one after another, until the line is empty, the courier gives up on one, or the work
    /// is stopped or replaced.
    private func work(for recipient: Recipient, id: Int) async {
        while !Task.isCancelled, isCurrent(id, for: recipient),
              let entry = queue.head(for: recipient), !entry.isGivenUp {
            let alert = entry.alert
            workers[recipient]?.step = .sending
            onReport(Report(recipient: recipient, alert: alert, status: .sending))
            log.debug("""
                Sending \(public: alert.kind.rawValue) \(redacted: alert.id) to \(redacted: recipient.id), \
                try \(entry.failures + 1)
                """)
            let failure: (any Error)?
            do {
                try await sender.send(alert, to: recipient)
                failure = nil
            } catch {
                failure = error
            }
            // Stopped while sending: what came of it no longer counts.
            guard isCurrent(id, for: recipient), !Task.isCancelled else { return }
            workers[recipient]?.step = .starting
            guard let failure else {
                queue.removeHead(for: recipient)
                log.info("Sent \(public: alert.kind.rawValue) \(redacted: alert.id) to \(redacted: recipient.id)")
                onReport(Report(recipient: recipient, alert: alert, status: .accepted(now())))
                continue
            }
            // Dropped or given up on: the line moves on, or stops at what was given up on.
            guard let delay = handleFailure(of: alert, to: recipient, failure: failure) else { continue }
            workers[recipient]?.step = .waitingToRetry
            do {
                try await stopwatch.sleep(for: delay)
            } catch {
                // Stopped, or a newer alert took this one's place: the work that replaced it carries on.
                return
            }
        }
        if isCurrent(id, for: recipient) {
            workers[recipient] = nil
        }
    }

    /// Counts a failure of `alert`, the first in `recipient`'s line, and decides what comes next: it's dropped for a
    /// newer alert behind it, given up on, or tried again.
    ///
    /// - Returns: The wait before it's tried again, or nil when it isn't: it was dropped or given up on.
    private func handleFailure(of alert: SafetyAlert, to recipient: Recipient, failure: any Error) -> Duration? {
        let (kind, alertID, who) = (alert.kind.rawValue, alert.id, recipient.id)
        let failures = queue.recordFailure(for: recipient)
        let givesUp = !retry.allowsRetry(afterFailures: failures)
        if givesUp {
            queue.giveUp(for: recipient)
        }
        // It was kept while it was with the sender; now it isn't, a newer alert may make it out of date.
        let dropped = queue.removeOutOfDate(for: recipient)
        if dropped.contains(alert) {
            log.warning("Couldn't send \(public: kind) \(redacted: alertID) to \(redacted: who): \(failure)")
            log.debug("Dropped \(dropped.count) alert(s) to \(redacted: who) after the failure: newer ones replace it")
            if let head = queue.head(for: recipient), !head.isGivenUp {
                onReport(Report(recipient: recipient, alert: head.alert, status: .waiting))
            }
            return nil
        }
        guard !givesUp else {
            log.error("""
                Gave up sending \(public: kind) \(redacted: alertID) to \(redacted: who) after \(failures) failure(s): \
                \(failure)
                """)
            onReport(Report(recipient: recipient, alert: alert, status: .failed(failures: failures)))
            return nil
        }
        let delay = retry.delay(afterFailures: failures, randomUnit: randomUnit())
        log.warning("""
            Couldn't send \(public: kind) \(redacted: alertID) to \(redacted: who), failure \(failures): \(failure)
            """)
        log.debug("Trying \(public: kind) \(redacted: alertID) to \(redacted: who) again in \(delay)")
        let nextAttempt = now().addingTimeInterval(delay.timeInterval)
        let status = Incident.DeliveryStatus.retrying(failures: failures, nextAttempt: nextAttempt)
        onReport(Report(recipient: recipient, alert: alert, status: status))
        return delay
    }
}
