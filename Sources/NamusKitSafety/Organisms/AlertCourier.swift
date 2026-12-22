import Foundation
import NamusKitCore

/// Takes alerts to their recipients through the app's sender: one at a time for each recipient, an incident's alerts in
/// the order they were raised, everyone at once, and tries each that fails again as the retry policy says.
///
/// An alert waiting to be tried again holds back only the alerts about its own incident: one about another incident
/// goes in the meantime, so a new SOS or missed check-in never waits out an earlier incident's retries.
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
    /// When each alert that failed is tried again, as the stopwatch will read then, by recipient and alert, until its
    /// next try starts. Kept for this launch only: a launch tries every alert at once.
    private var retryReadings: [Recipient: [UUID: Duration]] = [:]

    /// Where the work for one recipient stands.
    private enum WorkerStep: Equatable {
        /// About to pick the alert that goes next.
        case starting
        /// The alert with this identifier is with the sender now.
        case sending(UUID)
        /// Every alert that can go waits to be tried again.
        case waiting

        /// The identifier of the alert with the sender, if one is.
        var sendingID: UUID? {
            if case .sending(let id) = self { id } else { nil }
        }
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

    /// Sends `alert` to each of `recipients`, after what's already on its way to them about its incident, and takes out
    /// of their lines what it makes out of date. It doesn't wait for alerts about other incidents waiting to be tried
    /// again.
    func send(_ alert: SafetyAlert, to recipients: [Recipient]) {
        let kind = alert.kind.rawValue
        log.debug("Queued \(public: kind) \(redacted: alert.id) for \(recipients.count) recipient(s)")
        for recipient in recipients {
            let step = workers[recipient]?.step
            let removed = queue.add(alert, for: recipient, sparing: step?.sendingID)
            if !removed.isEmpty {
                forgetRetries(of: removed, for: recipient)
                log.debug("Dropped \(removed.count) alert(s) to \(redacted: recipient.id) that are out of date now")
            }
            let goesNow = queue.alertsToGo(for: recipient).contains { $0.alert.id == alert.id }
            if goesNow {
                onReport(Report(recipient: recipient, alert: alert, status: .waiting))
            }
            if step == nil || (step == .waiting && goesNow) {
                startWorker(for: recipient)
            }
        }
    }

    /// Picks up the alerts on their way, as after a launch: every alert that can go starts on its way.
    func resume() {
        let recipients = queue.recipients.sorted { $0.id < $1.id }
        guard !recipients.isEmpty else { return }
        log.notice("Resumed \(queue.count) alert(s) on their way to \(recipients.count) recipient(s)")
        for recipient in recipients where workers[recipient] == nil {
            let alerts = queue.alertsToGo(for: recipient)
            guard !alerts.isEmpty else { continue }
            for entry in alerts {
                onReport(Report(recipient: recipient, alert: entry.alert, status: .waiting))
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
        let revived = queue.revive()
        var count = 0
        for recipient in queue.recipients.sorted(by: { $0.id < $1.id }) {
            let waiting = retryReadings.removeValue(forKey: recipient) ?? [:]
            let givenUp = Set(revived[recipient]?.map(\.id) ?? [])
            let alerts = queue.alertsToGo(for: recipient).filter { entry in
                waiting[entry.alert.id] != nil || givenUp.contains(entry.alert.id)
            }
            guard !alerts.isEmpty else { continue }
            count += alerts.count
            for entry in alerts {
                onReport(Report(recipient: recipient, alert: entry.alert, status: .waiting))
            }
            // A send under way goes on, and the work picks these up after it.
            if workers[recipient]?.step.sendingID == nil {
                startWorker(for: recipient)
            }
        }
        return count
    }

    /// Stops all work, sends under way included, and keeps the alerts on their way, for ``resume()`` to try at once.
    func stop() {
        for worker in workers.values {
            worker.task.cancel()
        }
        workers = [:]
        retryReadings = [:]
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

    /// Sends `recipient`'s alerts one after another, each as soon as it can go, until none is left that can, or the
    /// work is stopped or replaced.
    private func work(for recipient: Recipient, id: Int) async {
        while !Task.isCancelled, isCurrent(id, for: recipient) {
            let alerts = queue.alertsToGo(for: recipient)
            let retries = retryReadings[recipient] ?? [:]
            let reading = stopwatch.elapsed
            guard let entry = alerts.first(where: { (retries[$0.alert.id] ?? .zero) <= reading }) else {
                // Every alert that can go waits to be tried again: wait for the first of them, unless none is left.
                guard let next = alerts.compactMap({ retries[$0.alert.id] }).min() else { break }
                workers[recipient]?.step = .waiting
                do {
                    try await stopwatch.sleep(until: next)
                } catch {
                    // Stopped, or a newer alert that goes now woke the line: the work that replaced it carries on.
                    return
                }
                continue
            }
            await deliver(entry, to: recipient, worker: id)
        }
        if isCurrent(id, for: recipient) {
            workers[recipient] = nil
        }
    }

    /// Sends `entry` to `recipient`, and takes in what comes of it, unless the work was stopped or replaced meanwhile.
    private func deliver(_ entry: AlertQueue.Entry, to recipient: Recipient, worker id: Int) async {
        let alert = entry.alert
        workers[recipient]?.step = .sending(alert.id)
        // The try under way spends the wait before it: the alert isn't waiting to be tried again while it's sent.
        forgetRetries(of: [alert], for: recipient)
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
            queue.remove(alert.id, for: recipient)
            log.info("Sent \(public: alert.kind.rawValue) \(redacted: alert.id) to \(redacted: recipient.id)")
            onReport(Report(recipient: recipient, alert: alert, status: .accepted(now())))
            return
        }
        handleFailure(of: alert, to: recipient, failure: failure)
    }

    /// Counts a failure of `alert` to `recipient`, and decides what comes next: it's dropped for a newer alert behind
    /// it, given up on, or tried again after a wait.
    private func handleFailure(of alert: SafetyAlert, to recipient: Recipient, failure: any Error) {
        let (kind, alertID, who) = (alert.kind.rawValue, alert.id, recipient.id)
        let failures = queue.recordFailure(of: alertID, for: recipient)
        let givesUp = !retry.allowsRetry(afterFailures: failures)
        if givesUp {
            queue.giveUp(alertID, for: recipient)
        }
        // It was kept while it was with the sender; now it isn't, a newer alert may make it out of date.
        let before = Set(queue.alertsToGo(for: recipient).map(\.alert.id))
        let dropped = queue.removeOutOfDate(for: recipient)
        forgetRetries(of: dropped, for: recipient)
        if dropped.contains(alert) {
            log.warning("Couldn't send \(public: kind) \(redacted: alertID) to \(redacted: who): \(failure)")
            log.debug("Dropped \(dropped.count) alert(s) to \(redacted: who) after the failure: newer ones replace it")
            for entry in queue.alertsToGo(for: recipient) where !before.contains(entry.alert.id) {
                onReport(Report(recipient: recipient, alert: entry.alert, status: .waiting))
            }
            return
        }
        guard !givesUp else {
            log.error("""
                Gave up sending \(public: kind) \(redacted: alertID) to \(redacted: who) after \(failures) failure(s): \
                \(failure)
                """)
            onReport(Report(recipient: recipient, alert: alert, status: .failed(failures: failures)))
            return
        }
        let delay = retry.delay(afterFailures: failures, randomUnit: randomUnit())
        log.warning("""
            Couldn't send \(public: kind) \(redacted: alertID) to \(redacted: who), failure \(failures): \(failure)
            """)
        log.debug("Trying \(public: kind) \(redacted: alertID) to \(redacted: who) again in \(delay)")
        retryReadings[recipient, default: [:]][alertID] = stopwatch.elapsed + delay
        let nextAttempt = now().addingTimeInterval(delay.timeInterval)
        let status = Incident.DeliveryStatus.retrying(failures: failures, nextAttempt: nextAttempt)
        onReport(Report(recipient: recipient, alert: alert, status: status))
    }

    /// Forgets when `alerts`, taken out of `recipient`'s line, were to be tried again.
    private func forgetRetries(of alerts: [SafetyAlert], for recipient: Recipient) {
        for alert in alerts {
            retryReadings[recipient]?[alert.id] = nil
        }
        if retryReadings[recipient]?.isEmpty == true {
            retryReadings[recipient] = nil
        }
    }
}
