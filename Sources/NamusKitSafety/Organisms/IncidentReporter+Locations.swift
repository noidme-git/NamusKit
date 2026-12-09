import Foundation
import NamusKitPlaces

// MARK: Locations

extension IncidentReporter {
    /// Starts looking for the person's location with the locator, unless a search is under way already. What it finds
    /// raises the incident waiting for it, or goes to the recipients of the ongoing one if it's newer than what went.
    func startSearch() {
        guard search == nil else {
            log.debug("Still looking for the location: no new search")
            return
        }
        searchNumber += 1
        let number = searchNumber
        let settings = locationSettings
        search = Task { [weak self, locator] in
            let result: Result<Location, PlacesError>
            do throws(PlacesError) {
                result = .success(try await locator.currentLocation(
                    precision: settings.precision,
                    timeout: settings.timeLimit,
                    maximumAge: settings.maximumAge
                ))
            } catch {
                result = .failure(error)
            }
            self?.finishSearch(number, with: result)
        }
    }

    /// Stops looking for the location, and the updates and searches that look again.
    func stopLocating() {
        search?.cancel()
        search = nil
        searchNumber += 1
        updates?.cancel()
        updates = nil
        nextSearch?.cancel()
        nextSearch = nil
    }

    /// Takes in what search number `number` found, unless a newer search, or none, has taken its place.
    func finishSearch(_ number: Int, with result: Result<Location, PlacesError>) {
        guard number == searchNumber else { return }
        search = nil
        switch result {
        case .success(let location):
            latestLocation = location
            log.debug("Found the location")
            if let pending {
                raiseNow(id: pending.id, kind: pending.kind, recipients: pending.recipients)
            } else {
                sendLocationUpdate()
            }
        case .failure(.notPermitted):
            log.notice("Location isn't allowed: alerts go without it")
            raisePendingWithoutLocation()
        case .failure(.cancelled):
            log.debug("Stopped looking for the location")
        case .failure(let error):
            log.notice("Couldn't find the location: \(error)")
            raisePendingWithoutLocation()
            searchAgainLater()
        }
    }

    /// Looks for the location again after the time a search may take, at least a second, while the incident is
    /// ongoing and no location has gone with it: an emergency keeps looking until the location is found.
    private func searchAgainLater() {
        guard incident?.isOngoing == true, sentLocation == nil, nextSearch == nil else { return }
        let wait = max(locationSettings.timeLimit, .seconds(1))
        let deadline = stopwatch.elapsed + wait
        log.debug("Looking for the location again in \(wait)")
        nextSearch = Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            self?.nextSearch = nil
            self?.startSearch()
        }
    }

    /// Raises the incident waiting for a location without one, as no search will find it now.
    private func raisePendingWithoutLocation() {
        guard let pending else { return }
        raiseNow(id: pending.id, kind: pending.kind, recipients: pending.recipients)
    }

    /// Looks for the location again every update interval while the incident is ongoing; nothing without an interval.
    func startUpdates() {
        updates?.cancel()
        updates = nil
        guard let interval = locationSettings.updateInterval, interval > .zero else { return }
        let first = stopwatch.elapsed + interval
        updates = Task { [weak self, stopwatch] in
            var next = first
            while !Task.isCancelled {
                do {
                    try await stopwatch.sleep(until: next)
                } catch {
                    return
                }
                next += interval
                self?.startSearch()
            }
        }
    }

    /// Sends the latest location found to the recipients of the ongoing incident, if it's newer than the one that went
    /// last.
    func sendLocationUpdate() {
        guard var incident, incident.isOngoing, let location = latestLocation else { return }
        if let sentLocation, sentLocation.date >= location.date {
            log.debug("No newer location for an update of \(redacted: incident.id)")
            return
        }
        let date = now()
        sentLocation = location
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
