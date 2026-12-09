import Foundation
import NamusKitPlaces

// MARK: Locations

extension IncidentReporter {
    /// Follows the device's location until ``stopFollowing()``, taking in each update the source gives.
    func follow() {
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

    /// Stops following the location, and the updates that send it.
    func stopFollowing() {
        following?.cancel()
        following = nil
        updates?.cancel()
        updates = nil
    }

    /// Takes in one update from the location source: a location, which may raise the incident waiting for one or
    /// follow one that went without it, a change of permission, or a moment without a location.
    func take(_ update: LocationUpdate) {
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

    /// Notes that the source stopped giving locations for good, and raises the incident waiting for one.
    func locationsEnded() {
        following = nil
        haveLocationsEnded = true
        log.notice("The location source stopped giving locations")
        if let pending {
            raiseNow(id: pending.id, kind: pending.kind, recipients: pending.recipients)
        }
    }

    /// Whether `location` is recent enough to count as where the person is now.
    func isFresh(_ location: Location) -> Bool {
        now().timeIntervalSince(location.date) <= locationSettings.maximumAge.seconds
    }

    /// Sends a newer location every update interval while the incident is ongoing; nothing without an interval.
    func startUpdates() {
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
    func sendLocationUpdate() {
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
