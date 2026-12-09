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
    private let log: Log
    /// The work under way for each recipient with alerts waiting.
    private var workers: [Recipient: Worker] = [:]
    private var lastWorkerID = 0

    /// The work of taking one recipient's alerts to them.
    private struct Worker {
        let id: Int
        let task: Task<Void, Never>
        /// Whether the first alert in the line is with the sender now, rather than waiting to be tried again.
        var isSending = false
    }

    /// Creates a courier, which sends nothing until it's asked to or resumed.
    ///
    /// - Parameters:
    ///   - queue: The alerts on their way, as saved before; none by default.
    ///   - sender: The app's way of sending.
    ///   - retry: When an alert that didn't go is tried again.
    ///   - stopwatch: Times the waits between tries.
    ///   - now: The date of each step.
    ///   - log: Where each step is written, under the caller's category.
    init(
        queue: AlertQueue = AlertQueue(),
        sender: any AlertSender,
        retry: SafetyAlert.RetryPolicy,
        stopwatch: Stopwatch,
        now: @escaping @Sendable () -> Date,
        log: Log
    ) {
        self.queue = queue
        self.sender = sender
        self.retry = retry
        self.stopwatch = stopwatch
        self.now = now
        self.log = log
    }

    /// Whether nothing is on its way.
    var isIdle: Bool {
        queue.isEmpty
    }

    /// Sends `alert` to each of `recipients`, after what's already on its way to them, and takes out of their lines
    /// what it makes out of date.
    func send(_ alert: SafetyAlert, to recipients: [Recipient]) {
        log.debug("Queued \(public: alert.kind.rawValue) \(redacted: alert.id) for \(recipients.count) recipient(s)")
        for recipient in recipients {
            let worker = workers[recipient]
            let previousHead = queue.head(for: recipient)?.alert.id
            let removed = queue.add(alert, for: recipient, keepingHead: worker?.isSending == true)
            if !removed.isEmpty {
                log.debug("Dropped \(removed.count) alert(s) to \(redacted: recipient.id) that are out of date now")
            }
            let head = queue.head(for: recipient)
            if head?.alert.id == alert.id {
                onReport(Report(recipient: recipient, alert: alert, status: .waiting))
            }
            if worker == nil || (worker?.isSending == false && head?.alert.id != previousHead) {
                // Nothing's under way for them, or what was waiting to be tried again was taken out: start on the new
                // first alert at once.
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

    /// Tries again every alert the courier gave up on, from the first try.
    ///
    /// - Returns: How many alerts go again.
    @discardableResult
    func retryGivenUp() -> Int {
        let revived = queue.revive().sorted { $0.id < $1.id }
        for recipient in revived {
            if let head = queue.head(for: recipient) {
                onReport(Report(recipient: recipient, alert: head.alert, status: .waiting))
            }
            workers[recipient]?.task.cancel()
            startWorker(for: recipient)
        }
        return revived.count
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
            // What the log names: the alert's kind, and its identifier and recipient, redacted.
            let (kind, alertID, who) = (alert.kind.rawValue, alert.id, recipient.id)
            workers[recipient]?.isSending = true
            onReport(Report(recipient: recipient, alert: alert, status: .sending))
            log.debug("Sending \(public: kind) \(redacted: alertID) to \(redacted: who), try \(entry.failures + 1)")
            let failure: (any Error)?
            do {
                try await sender.send(alert, to: recipient)
                failure = nil
            } catch {
                failure = error
            }
            // Stopped while sending: what came of it no longer counts.
            guard isCurrent(id, for: recipient), !Task.isCancelled else { return }
            workers[recipient]?.isSending = false
            guard let failure else {
                queue.removeHead(for: recipient)
                log.info("Delivered \(public: kind) \(redacted: alertID) to \(redacted: who)")
                onReport(Report(recipient: recipient, alert: alert, status: .delivered(now())))
                continue
            }
            let failures = queue.recordFailure(for: recipient)
            guard retry.allowsRetry(afterFailures: failures) else {
                queue.giveUp(for: recipient)
                log.error("""
                    Gave up sending \(public: kind) \(redacted: alertID) to \(redacted: who) \
                    after \(failures) failure(s): \(failure)
                    """)
                onReport(Report(recipient: recipient, alert: alert, status: .failed(failures: failures)))
                break
            }
            let delay = retry.delay(afterFailures: failures)
            log.warning("""
                Couldn't send \(public: kind) \(redacted: alertID) to \(redacted: who), \
                failure \(failures): \(failure)
                """)
            log.debug("Trying \(public: kind) \(redacted: alertID) to \(redacted: who) again in \(delay)")
            let nextAttempt = now().addingTimeInterval(delay.seconds)
            let status = Incident.DeliveryStatus.retrying(failures: failures, nextAttempt: nextAttempt)
            onReport(Report(recipient: recipient, alert: alert, status: status))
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
}
