import Foundation
import NamusKitCore
import NamusKitPlaces

/// Tells the people the app chose about one incident at a time: raises it with the person's location, keeps sending
/// where they are while it's ongoing, and ends it with an all-clear.
///
/// The SOS and the check-in timer each own one. It looks for the person's location with NamusKitPlaces' ``Locator``
/// from ``prepare()``, so the first alert can carry it, and waits for it only until the deadline its owner gives: an
/// alert that goes without one is followed by an update as soon as the location is found. Its ``AlertCourier`` takes
/// each alert to each recipient, and it keeps the ``incident`` up to date with how they're getting on.
@MainActor
final class IncidentReporter {
    /// What a reporter keeps between launches: the incident it last raised, the one about to be raised, and the alerts
    /// on their way.
    struct Record: Sendable, Hashable, Codable {
        /// The incident last raised, ongoing or ended; nil for none.
        var incident: Incident?
        /// The incident waiting for a location before it's raised, which the next launch raises at once; nil for none.
        var pending: PendingIncident?
        /// The alerts on their way, about this incident or earlier ones.
        var queue: AlertQueue
    }

    /// How the reporter looks for locations.
    struct LocationSettings: Sendable, Hashable {
        /// How precise the locations that go out are.
        var precision: LocationPrecision
        /// How long a search for the location may take, and how long, from when it's prepared, the first alert waits.
        var timeLimit: Duration
        /// How old a location may be and still count as where the person is now.
        var maximumAge: Duration
        /// How often a newer location follows while the incident is ongoing; nil for never.
        var updateInterval: Duration?
    }

    /// An incident waiting for a location before it's raised: what it is, who it alerts, and the identifiers it and
    /// its first alert go with.
    struct PendingIncident: Sendable, Hashable, Codable {
        /// Identifies the incident.
        var id: UUID
        /// Identifies its first alert.
        var alertID: UUID
        /// What kind of emergency it is.
        var kind: Incident.Kind
        /// Who it alerts.
        var recipients: [Recipient]
    }

    /// The incident raised last: ongoing, or ended with its all-clear on its way or sent. Nil before one is raised, and
    /// from ``prepare()`` until the next one is.
    var incident: Incident?
    /// How the reporter looks for locations. A change applies from the next search.
    var locationSettings: LocationSettings
    /// When an alert that didn't go is tried again.
    var retry: SafetyAlert.RetryPolicy {
        get { courier.retry }
        set { courier.retry = newValue }
    }
    /// Hears every change to the incident or to the alerts on their way, so the owner can show and save them.
    var onChange: () -> Void = {}

    let courier: AlertCourier
    let locator: Locator
    let stopwatch: Stopwatch
    let now: @Sendable () -> Date
    let log: Log

    /// The incident waiting for a location, if any.
    var pending: PendingIncident?
    /// Raises the incident waiting for a location once its deadline passes.
    var pendingDeadline: TimedStep?
    /// Whether an incident is being prepared: from ``prepare()`` until it's raised or given up on.
    var isPreparing = false
    /// The search for the location under way, if any.
    var search: Task<Void, Never>?
    /// Counts searches, so the result of one that's been superseded is left out.
    var searchNumber = 0
    /// Starts the next search on the update interval while the incident is ongoing.
    var updates: TimedStep?
    /// Starts another search a while after one that found nothing, while no location has gone with the incident.
    var nextSearch: TimedStep?
    /// The latest location found since the incident was prepared.
    var latestLocation: Location?
    /// The latest location that went out with an alert about the incident.
    var sentLocation: Location?

    /// Creates a reporter, which does nothing until its owner calls ``resume()`` or ``prepare()``.
    ///
    /// - Parameters:
    ///   - record: What the reporter kept at the last launch, or nil for nothing.
    ///   - sender: The app's way of sending alerts.
    ///   - locator: Finds where the person is.
    ///   - locationSettings: How the reporter looks for locations.
    ///   - retry: When an alert that didn't go is tried again.
    ///   - stopwatch: Times the waits.
    ///   - now: Dates alerts and incidents.
    ///   - randomUnit: A random number from 0 up to 1 for each retry's jitter; the system's by default.
    ///   - log: Where every step is written, under the owner's category.
    init(
        record: Record?,
        sender: any AlertSender,
        locator: Locator,
        locationSettings: LocationSettings,
        retry: SafetyAlert.RetryPolicy,
        stopwatch: Stopwatch,
        now: @escaping @Sendable () -> Date,
        randomUnit: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) },
        log: Log
    ) {
        courier = AlertCourier(
            queue: record?.queue ?? AlertQueue(),
            sender: sender,
            retry: retry,
            stopwatch: stopwatch,
            now: now,
            randomUnit: randomUnit,
            log: log
        )
        incident = record?.incident
        pending = record?.pending
        self.locator = locator
        self.locationSettings = locationSettings
        self.stopwatch = stopwatch
        self.now = now
        self.log = log
        courier.onReport = { [weak self] report in
            self?.take(report)
        }
    }

    /// What to keep for the next launch: the incidents and the alerts on their way.
    var record: Record {
        Record(incident: incident, pending: pending, queue: courier.queue)
    }

    /// Whether the reporter has nothing to do: no incident ongoing or waiting for a location, and no alert on its way.
    var isIdle: Bool {
        incident?.isOngoing != true && pending == nil && courier.isIdle && !isPreparing
    }

    /// Takes in what a launch kept that couldn't be read when the reporter was made, in place of what it has: call
    /// ``resume()`` next to pick up where it left off.
    func restore(_ record: Record) {
        stop()
        incident = record.incident
        pending = record.pending
        courier.restore(record.queue)
    }

    /// Whether an incident is waiting for a location before it's raised.
    var isWaitingForLocation: Bool {
        pending != nil
    }

    // MARK: Raising and ending

    /// Picks up where the last launch left off: the alerts on their way go on, an incident that was waiting for a
    /// location is raised at once, and an ongoing incident looks for the location again, sends it as soon as it's
    /// found, and goes on sending newer ones.
    func resume() {
        courier.resume()
        if let pending {
            log.notice("""
                Raising \(public: pending.kind.rawValue) \(redacted: pending.id) at once: \
                it was waiting for a location when the app stopped
                """)
            raiseNow(pending)
        }
        guard let incident, incident.isOngoing else { return }
        log.notice("Resumed ongoing \(public: incident.kind.rawValue) \(redacted: incident.id)")
        startSearch()
        startUpdates()
    }

    /// Starts looking for the person's location for an incident about to be raised, so its first alert can carry it.
    /// The incident raised before is no longer shown, though its alerts still on their way go on.
    func prepare() {
        stopLocating()
        latestLocation = nil
        sentLocation = nil
        incident = nil
        isPreparing = true
        log.debug("Looking for the location for an incident about to be raised")
        startSearch()
        onChange()
    }

    /// Raises an incident: its first alert goes to `recipients` with the location, as soon as it's found, the search
    /// ends without it, or the deadline passes, whichever comes first.
    ///
    /// - Parameters:
    ///   - kind: What kind of emergency it is.
    ///   - id: Identifies the incident; a new one by default.
    ///   - alertID: Identifies its first alert; a new one by default.
    ///   - recipients: Who to alert, without repeats.
    ///   - deadline: The latest the first alert waits for a location, as a reading of the stopwatch.
    func raise(
        _ kind: Incident.Kind,
        id: UUID = UUID(),
        alertID: UUID = UUID(),
        alerting recipients: [Recipient],
        locationDeadline deadline: Duration
    ) {
        cancelPending()
        let incident = PendingIncident(id: id, alertID: alertID, kind: kind, recipients: recipients)
        if latestLocation != nil {
            log.debug("Raising \(public: kind.rawValue) \(redacted: id) with the location found")
            raiseNow(incident)
        } else if search == nil {
            log.notice("Raising \(public: kind.rawValue) \(redacted: id) without a location: none was found")
            raiseNow(incident)
        } else if stopwatch.elapsed >= deadline {
            log.notice("Raising \(public: kind.rawValue) \(redacted: id) without a location: none came in time")
            raiseNow(incident)
        } else {
            log.debug("""
                Waiting up to \(deadline - stopwatch.elapsed) for a location before raising \
                \(public: kind.rawValue) \(redacted: id)
                """)
            pending = incident
            pendingDeadline = TimedStep(at: deadline, on: stopwatch) { [weak self] in
                self?.deadlinePassed()
            }
            onChange()
        }
    }

    /// Raises the incident waiting for a location now, without one; the location follows as soon as it's found. Does
    /// nothing when none is waiting.
    func raiseWithoutWaiting() {
        guard let pending else { return }
        log.notice("Raising \(public: pending.kind.rawValue) \(redacted: pending.id) without waiting for a location")
        raiseNow(pending)
    }

    /// Gives up on the incident being prepared, or waiting for a location, which then never goes, and stops looking
    /// for the location unless an incident is ongoing.
    func cancel() {
        isPreparing = false
        if let pending {
            cancelPending()
            log.debug("Dropped \(public: pending.kind.rawValue) \(redacted: pending.id) before it went")
            onChange()
        }
        if incident?.isOngoing != true {
            stopLocating()
        }
    }

    /// Ends the ongoing incident: the person is safe. The all-clear goes to every recipient after the incident's first
    /// alert, and takes the place of the location updates that haven't gone yet.
    func end() {
        guard var incident, incident.isOngoing else { return }
        let date = now()
        incident.endDate = date
        self.incident = incident
        stopLocating()
        log.info("Ended \(public: incident.kind.rawValue) \(redacted: incident.id): sending the all-clear")
        courier.send(
            SafetyAlert(incidentID: incident.id, kind: .allClear, date: date),
            to: incident.recipients
        )
        onChange()
    }

    /// Tries again now every alert waiting to be tried again or given up on.
    ///
    /// - Returns: How many alerts are tried again.
    @discardableResult
    func retryNow() -> Int {
        let count = courier.retryNow()
        onChange()
        return count
    }

    /// Forgets everything without sending anything more: the incident, what it waits for, and the alerts on their way.
    func discard() {
        cancelPending()
        isPreparing = false
        stopLocating()
        courier.removeAll()
        incident = nil
        latestLocation = nil
        sentLocation = nil
        onChange()
    }

    /// Stops all work, keeping what's on its way, and an incident waiting for a location, for the next launch.
    func stop() {
        pendingDeadline?.cancel()
        pendingDeadline = nil
        stopLocating()
        courier.stop()
    }

    // MARK: Steps

    private func cancelPending() {
        pendingDeadline?.cancel()
        pendingDeadline = nil
        pending = nil
    }

    private func deadlinePassed() {
        guard let pending else { return }
        log.notice("""
            No location came in time for \(public: pending.kind.rawValue) \(redacted: pending.id): \
            raising it without one
            """)
        raiseNow(pending)
    }

    /// Raises `raised` now, with the latest location found, if any.
    func raiseNow(_ raised: PendingIncident) {
        cancelPending()
        isPreparing = false
        let date = now()
        let location = latestLocation
        let alertKind: SafetyAlert.Kind = raised.kind == .sos ? .sos : .missedCheckIn
        incident = Incident(
            id: raised.id,
            kind: raised.kind,
            startDate: date,
            deliveries: raised.recipients.map {
                Incident.Delivery(recipient: $0, alertKind: alertKind, status: .waiting)
            },
            lastLocationDate: location == nil ? nil : date
        )
        sentLocation = location
        log.info("""
            Raised \(public: raised.kind.rawValue) \(redacted: raised.id) for \(raised.recipients.count) \
            recipient(s), with a location: \(location != nil)
            """)
        courier.send(
            SafetyAlert(id: raised.alertID, incidentID: raised.id, kind: alertKind, date: date, location: location),
            to: raised.recipients
        )
        startUpdates()
        onChange()
    }

    private func take(_ report: AlertCourier.Report) {
        defer { onChange() }
        guard var incident, report.alert.incidentID == incident.id,
              let index = incident.deliveries.firstIndex(where: { $0.recipient == report.recipient })
        else { return }
        incident.deliveries[index].alertKind = report.alert.kind
        incident.deliveries[index].status = report.status
        if case .accepted(let date) = report.status, report.alert.kind.opensIncident,
           incident.deliveries[index].acceptedDate == nil {
            incident.deliveries[index].acceptedDate = date
        }
        self.incident = incident
    }
}

extension AlertPolicy {
    /// How a reporter following this policy looks for locations.
    var locationSettings: IncidentReporter.LocationSettings {
        IncidentReporter.LocationSettings(
            precision: locationPrecision,
            timeLimit: locationTimeLimit,
            maximumAge: maximumLocationAge,
            updateInterval: locationUpdateInterval
        )
    }
}
