import Foundation
import NamusKitCore
import NamusKitPlaces

/// Tells the people the app chose about one incident at a time: raises it with the person's location, keeps sending
/// where they are while it's ongoing, and ends it with an all-clear.
///
/// The SOS and the check-in timer each own one. It follows the device's location from ``prepare()``, so the first
/// alert can carry a fresh location, and waits for one only until the deadline its owner gives: an alert that goes
/// without one is followed by an update as soon as a location comes. Its ``AlertCourier`` takes each alert to each
/// recipient, and it keeps the ``incident`` up to date with how they're getting on.
@MainActor
final class IncidentReporter {
    /// What a reporter keeps between launches: the incident it last raised, and the alerts on their way.
    struct Record: Sendable, Hashable, Codable {
        /// The incident last raised, ongoing or ended; nil for none.
        var incident: Incident?
        /// The alerts on their way, about this incident or earlier ones.
        var queue: AlertQueue
    }

    /// How the reporter uses locations.
    struct LocationSettings: Sendable, Hashable {
        /// How long, from when it's prepared, the first alert waits for a location.
        var timeLimit: Duration
        /// How old a location may be and still count as where the person is now.
        var maximumAge: Duration
        /// How often a newer location follows while the incident is ongoing; nil for never.
        var updateInterval: Duration?
    }

    /// An incident waiting for a location before it's raised.
    private struct PendingIncident {
        let id: UUID
        let kind: Incident.Kind
        let recipients: [Recipient]
        let deadline: Task<Void, Never>
    }

    /// The incident raised last: ongoing, or ended with its all-clear on its way or delivered. Nil before one is
    /// raised, and from ``prepare()`` until the next one is.
    private(set) var incident: Incident?
    /// How the reporter uses locations. A change applies from the next incident.
    var locationSettings: LocationSettings
    /// When an alert that didn't go is tried again.
    var retry: SafetyAlert.RetryPolicy {
        get { courier.retry }
        set { courier.retry = newValue }
    }
    /// Hears every change to the incident or to the alerts on their way, so the owner can show and save them.
    var onChange: () -> Void = {}

    private let courier: AlertCourier
    private let locations: any LocationSource
    private let stopwatch: Stopwatch
    private let now: @Sendable () -> Date
    private let log: Log

    private var pending: PendingIncident?
    /// Follows the device's location while an incident is prepared, waiting or ongoing.
    private var following: Task<Void, Never>?
    /// Sends a newer location every update interval while the incident is ongoing.
    private var updates: Task<Void, Never>?
    /// The latest location the source gave since the incident was prepared.
    private var latestLocation: Location?
    /// The latest location that went out with an alert about the incident.
    private var sentLocation: Location?
    /// Whether the incident's alerts haven't carried a location fresh enough yet: the next fresh one goes at once.
    private var needsLocation = false
    /// Whether the person lets the app have their location, as far as the source has said.
    private var isLocationAllowed = true
    /// Whether the source stopped giving locations for good.
    private var haveLocationsEnded = false

    /// Creates a reporter, which does nothing until its owner calls ``resume()`` or ``prepare()``.
    ///
    /// - Parameters:
    ///   - record: What the reporter kept at the last launch, or nil for nothing.
    ///   - sender: The app's way of sending alerts.
    ///   - locations: Where the device's location comes from.
    ///   - locationSettings: How the reporter uses locations.
    ///   - retry: When an alert that didn't go is tried again.
    ///   - stopwatch: Times the waits.
    ///   - now: Dates alerts and incidents.
    ///   - log: Where every step is written, under the owner's category.
    init(
        record: Record?,
        sender: any AlertSender,
        locations: any LocationSource,
        locationSettings: LocationSettings,
        retry: SafetyAlert.RetryPolicy,
        stopwatch: Stopwatch,
        now: @escaping @Sendable () -> Date,
        log: Log
    ) {
        courier = AlertCourier(
            queue: record?.queue ?? AlertQueue(),
            sender: sender,
            retry: retry,
            stopwatch: stopwatch,
            now: now,
            log: log
        )
        incident = record?.incident
        self.locations = locations
        self.locationSettings = locationSettings
        self.stopwatch = stopwatch
        self.now = now
        self.log = log
        courier.onReport = { [weak self] report in
            self?.take(report)
        }
    }

    /// What to keep for the next launch: the incident and the alerts on their way.
    var record: Record {
        Record(incident: incident, queue: courier.queue)
    }

    /// Whether an incident is waiting for a location before it's raised.
    var isWaitingForLocation: Bool {
        pending != nil
    }

    // MARK: Raising and ending

    /// Picks up where the last launch left off: the alerts on their way go on, and an ongoing incident follows the
    /// location again and sends a fresh one as soon as it comes.
    func resume() {
        courier.resume()
        guard let incident, incident.isOngoing else { return }
        log.notice("Resumed ongoing \(public: incident.kind.rawValue) \(redacted: incident.id)")
        needsLocation = true
        follow()
        startUpdates()
    }

    /// Starts following the device's location for an incident about to be raised, so its first alert can carry where
    /// the person is. The incident raised before is no longer shown, though its alerts still on their way go on.
    func prepare() {
        stopFollowing()
        latestLocation = nil
        sentLocation = nil
        needsLocation = false
        isLocationAllowed = true
        haveLocationsEnded = false
        incident = nil
        log.debug("Following the location for an incident about to be raised")
        follow()
        onChange()
    }

    /// Raises an incident: its first alert goes to `recipients` with a fresh location, as soon as there's one or the
    /// deadline passes, whichever comes first.
    ///
    /// - Parameters:
    ///   - kind: What kind of emergency it is.
    ///   - recipients: Who to alert, without repeats.
    ///   - deadline: The latest the first alert waits for a location, as a reading of the stopwatch.
    func raise(_ kind: Incident.Kind, alerting recipients: [Recipient], locationDeadline deadline: Duration) {
        pending?.deadline.cancel()
        pending = nil
        let id = UUID()
        if let location = latestLocation, isFresh(location) {
            log.debug("Raising \(public: kind.rawValue) \(redacted: id) with the location it has")
            raiseNow(id: id, kind: kind, recipients: recipients)
        } else if !isLocationAllowed {
            log.notice("Raising \(public: kind.rawValue) \(redacted: id) without a fresh location: it isn't allowed")
            raiseNow(id: id, kind: kind, recipients: recipients)
        } else if haveLocationsEnded {
            log.notice("Raising \(public: kind.rawValue) \(redacted: id) without a fresh location: the source has stopped")
            raiseNow(id: id, kind: kind, recipients: recipients)
        } else if stopwatch.elapsed >= deadline {
            log.notice("Raising \(public: kind.rawValue) \(redacted: id) without a fresh location: none came in time")
            raiseNow(id: id, kind: kind, recipients: recipients)
        } else {
            let wait = deadline - stopwatch.elapsed
            log.debug("Waiting up to \(wait) for a location before raising \(public: kind.rawValue) \(redacted: id)")
            let timer = Task { [weak self, stopwatch] in
                do {
                    try await stopwatch.sleep(until: deadline)
                } catch {
                    return
                }
                self?.deadlinePassed(for: id)
            }
            pending = PendingIncident(id: id, kind: kind, recipients: recipients, deadline: timer)
        }
    }

    /// Raises the incident waiting for a location now, with the location it has, if any; a fresh one follows when it
    /// comes. Does nothing when none is waiting.
    func raiseWithoutWaiting() {
        guard let pending else { return }
        log.notice("Raising \(public: pending.kind.rawValue) \(redacted: pending.id) without waiting for a location")
        raiseNow(id: pending.id, kind: pending.kind, recipients: pending.recipients)
    }

    /// Gives up on the incident being prepared, or waiting for a location, which then never goes, and stops following
    /// the location unless an incident is ongoing.
    func cancel() {
        if let pending {
            pending.deadline.cancel()
            self.pending = nil
            log.debug("Dropped \(public: pending.kind.rawValue) \(redacted: pending.id) before it went")
        }
        if incident?.isOngoing != true {
            stopFollowing()
        }
    }

    /// Ends the ongoing incident: the person is safe. The all-clear goes to every recipient, and takes the place of the
    /// alerts about the incident that haven't gone yet.
    func end() {
        guard var incident, incident.isOngoing else { return }
        let date = now()
        incident.endDate = date
        self.incident = incident
        stopFollowing()
        log.info("Ended \(public: incident.kind.rawValue) \(redacted: incident.id): sending the all-clear")
        courier.send(
            SafetyAlert(incidentID: incident.id, kind: .allClear, date: date),
            to: incident.recipients
        )
        onChange()
    }

    /// Tries again every alert the courier gave up on.
    ///
    /// - Returns: How many alerts go again.
    @discardableResult
    func retryGivenUp() -> Int {
        let count = courier.retryGivenUp()
        onChange()
        return count
    }

    /// Forgets everything without sending anything more: the incident, what it waits for, and the alerts on their way.
    func discard() {
        pending?.deadline.cancel()
        pending = nil
        stopFollowing()
        courier.removeAll()
        incident = nil
        latestLocation = nil
        sentLocation = nil
        onChange()
    }

    /// Stops all work, keeping what's on its way for the next launch.
    func stop() {
        pending?.deadline.cancel()
        pending = nil
        stopFollowing()
        courier.stop()
    }

    // MARK: Steps

    private func deadlinePassed(for id: UUID) {
        guard let pending, pending.id == id else { return }
        log.notice(
            "No fresh location came in time for \(public: pending.kind.rawValue) \(redacted: id): raising it without one"
        )
        raiseNow(id: id, kind: pending.kind, recipients: pending.recipients)
    }

    private func raiseNow(id: UUID, kind: Incident.Kind, recipients: [Recipient]) {
        pending?.deadline.cancel()
        pending = nil
        let date = now()
        let location = latestLocation
        let alertKind: SafetyAlert.Kind = kind == .sos ? .sos : .missedCheckIn
        incident = Incident(
            id: id,
            kind: kind,
            startDate: date,
            deliveries: recipients.map { Incident.Delivery(recipient: $0, alert: alertKind, status: .waiting) },
            lastLocationDate: location == nil ? nil : date
        )
        sentLocation = location
        needsLocation = location.map { !isFresh($0) } ?? true
        log.info(
            "Raised \(public: kind.rawValue) \(redacted: id) for \(recipients.count) recipient(s), with a location: \(location != nil)"
        )
        courier.send(SafetyAlert(incidentID: id, kind: alertKind, date: date, location: location), to: recipients)
        startUpdates()
        onChange()
    }

    private func take(_ report: AlertCourier.Report) {
        defer { onChange() }
        guard var incident, report.alert.incidentID == incident.id,
              let index = incident.deliveries.firstIndex(where: { $0.recipient == report.recipient })
        else { return }
        incident.deliveries[index].alert = report.alert.kind
        incident.deliveries[index].status = report.status
        if case .delivered(let date) = report.status, report.alert.kind.opensIncident,
           incident.deliveries[index].reachedDate == nil {
            incident.deliveries[index].reachedDate = date
        }
        self.incident = incident
    }

    // MARK: Locations

    private func follow() {
        following?.cancel()
        following = Task { [weak self, locations] in
            for await update in locations.locationUpdates() {
                guard let self, !Task.isCancelled else { return }
                self.take(update)
            }
            guard !Task.isCancelled else { return }
            self?.locationsEnded()
        }
    }

    private func stopFollowing() {
        following?.cancel()
        following = nil
        updates?.cancel()
        updates = nil
    }

    private func take(_ update: LocationUpdate) {
        switch update {
        case .location(let location):
            latestLocation = location
            isLocationAllowed = true
            let isFresh = isFresh(location)
            log.debug("Got a location, fresh: \(isFresh)")
            guard isFresh else { return }
            if let pending {
                log.debug("Raising \(public: pending.kind.rawValue) \(redacted: pending.id): a fresh location came")
                raiseNow(id: pending.id, kind: pending.kind, recipients: pending.recipients)
            } else if needsLocation {
                sendLocationUpdate()
            }
        case .permissionChanged(let permission):
            isLocationAllowed = permission.allowsUpdates
            guard !permission.allowsUpdates else {
                log.debug("Location is allowed")
                return
            }
            log.notice("Location isn't allowed: alerts go without it")
            if let pending {
                raiseNow(id: pending.id, kind: pending.kind, recipients: pending.recipients)
            }
        case .unavailable:
            log.debug("The location is unavailable for now")
        }
    }

    private func locationsEnded() {
        following = nil
        haveLocationsEnded = true
        log.notice("The location source stopped giving locations")
        if let pending {
            raiseNow(id: pending.id, kind: pending.kind, recipients: pending.recipients)
        }
    }

    private func isFresh(_ location: Location) -> Bool {
        now().timeIntervalSince(location.date) <= locationSettings.maximumAge.seconds
    }

    private func startUpdates() {
        updates?.cancel()
        updates = nil
        guard let interval = locationSettings.updateInterval, interval > .zero else { return }
        updates = Task { [weak self, stopwatch] in
            while !Task.isCancelled {
                do {
                    try await stopwatch.sleep(for: interval)
                } catch {
                    return
                }
                self?.sendLocationUpdate()
            }
        }
    }

    /// Sends the latest location to the recipients, if it's newer than the one that went last.
    private func sendLocationUpdate() {
        guard var incident, incident.isOngoing else { return }
        guard let location = latestLocation, isFresh(location) else {
            log.debug("No fresh location for an update of \(redacted: incident.id)")
            return
        }
        if let sentLocation, sentLocation.date >= location.date {
            log.debug("No newer location for an update of \(redacted: incident.id)")
            return
        }
        let date = now()
        sentLocation = location
        needsLocation = false
        incident.lastLocationDate = date
        self.incident = incident
        log.info("Sending a location update for \(redacted: incident.id)")
        courier.send(
            SafetyAlert(incidentID: incident.id, kind: .locationUpdate, date: date, location: location),
            to: incident.recipients
        )
        onChange()
    }
}
