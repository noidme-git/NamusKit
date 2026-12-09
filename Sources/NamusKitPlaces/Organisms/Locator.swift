import Foundation
import NamusKitCore

/// Finds where the person is, once, with their permission, as precisely as the app needs and no more.
///
/// ```swift
/// let locator = Locator(source: SystemLocationSource(log: log), log: log)
/// let here = try await locator.currentLocation(precision: .neighborhood)
/// let channels = Geohash.cells(covering: Region(center: here.coordinate, radius: .kilometers(2)))
/// ```
///
/// It asks the person for while-in-use access the first time, follows the device's location until a recent location
/// accurate enough for the precision comes, coarsens it to the precision, and stops following. A ``LocationShare``
/// follows the location for longer; a locator is for a moment.
public struct Locator: Sendable {
    private let source: any LocationSource
    private let stopwatch: Stopwatch
    private let now: @Sendable () -> Date
    private let log: Log

    /// Creates a locator.
    ///
    /// - Parameters:
    ///   - source: Where locations come from: ``SystemLocationSource`` in the app.
    ///   - clock: The clock timeouts are measured on.
    ///   - now: The date, to tell how old a location is.
    ///   - log: Where the locator notes what it does, under the "places" category: permission asked and answered, the
    ///     precision asked for, locations left out as old or rough, and searches that found nothing. Never where
    ///     anyone is.
    public init(
        source: any LocationSource,
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        var log = log
        log.category = "places"
        self.source = source
        stopwatch = Stopwatch(clock)
        self.now = now
        self.log = log
    }

    /// What the person lets the app know now.
    public var authorization: LocationAuthorization {
        get async {
            await source.authorization
        }
    }

    /// Asks the person to let the app have their location for `scope`, if the system can still ask, and returns what
    /// they allow then. See ``LocationSource/requestAuthorization(_:)``.
    public func requestAuthorization(_ scope: LocationAuthorization.Scope) async -> LocationAuthorization {
        log.info("Asking for location permission \(public: scope.rawValue)")
        let authorization = await source.requestAuthorization(scope)
        log.notice("Location permission after asking: \(public: authorization.logName)")
        return authorization
    }

    /// Where the person is now, coarsened to `precision`.
    ///
    /// When the app hasn't asked yet, it asks for while-in-use access first. It returns the first location that's
    /// no older than `maximumAge` and accurate enough for the precision: 100 m when exact, 1 km for a
    /// neighbourhood, 5 km for a district. If none comes within `timeout`, it returns the most accurate recent one
    /// that came, if any.
    ///
    /// - Parameters:
    ///   - precision: How precise the location needs to be; a district's by default, the coarsest.
    ///   - timeout: How long to look.
    ///   - maximumAge: The oldest a location may be, by its date, to count.
    /// - Throws: ``PlacesError/notAuthorized(_:)`` when the person doesn't let the app have their location, or stops
    ///   letting it while it looks; ``PlacesError/locationUnavailable`` when no recent location came in time, or the
    ///   system stopped giving locations; ``PlacesError/cancelled`` when the task is cancelled.
    public func currentLocation(
        precision: LocationPrecision = .district,
        timeout: Duration = .seconds(15),
        maximumAge: Duration = .seconds(60)
    ) async throws(PlacesError) -> Location {
        var authorization = await source.authorization
        if authorization.access == .notDetermined {
            authorization = await requestAuthorization(.whileInUse)
        }
        guard authorization.allowsUpdates else {
            log.warning("Can't find the location: permission is \(public: authorization.logName)")
            throw .notAuthorized(authorization.access)
        }
        log.info("Finding the location at \(public: precision.rawValue) precision, within \(timeout)")
        let location = try await search(
            LocationSearch(precision: precision, maximumAge: maximumAge),
            until: stopwatch.elapsed + timeout
        )
        return location.coarsened(to: precision)
    }

    /// What can end a search, besides the source's updates.
    private enum SearchEvent: Sendable {
        case update(LocationUpdate)
        case sourceEnded
        case timedOut
    }

    /// Follows the source's updates through `search` until it finds a location, the stopwatch reads `deadline`, or
    /// the search can't go on.
    ///
    /// One child task forwards the source's updates and another waits for the deadline, both into one stream of
    /// events that this task reads; the group cancels both when the search is over, and ends with it.
    private func search(_ search: LocationSearch, until deadline: Duration) async throws(PlacesError) -> Location {
        var search = search
        let (events, continuation) = AsyncStream.makeStream(of: SearchEvent.self)
        defer { continuation.finish() }
        // Subscribed here, before anything waits, so a location reported meanwhile isn't missed.
        let updates = source.locationUpdates()
        let outcome = await withTaskGroup(of: Void.self) { group -> Result<Location, PlacesError> in
            group.addTask {
                for await update in updates {
                    continuation.yield(.update(update))
                }
                continuation.yield(.sourceEnded)
            }
            group.addTask { [stopwatch] in
                do {
                    try await stopwatch.sleep(until: deadline)
                    continuation.yield(.timedOut)
                } catch {
                    // Cancelled: the search is over.
                }
            }
            defer { group.cancelAll() }
            for await event in events where !Task.isCancelled {
                do throws(PlacesError) {
                    switch event {
                    case .update(let update):
                        if let location = try take(search.receive(update, now: now())) {
                            return .success(location)
                        }
                    case .sourceEnded:
                        return .success(try fallBack(on: search, reason: "the system stopped giving locations"))
                    case .timedOut:
                        return .success(try fallBack(on: search, reason: "time ran out"))
                    }
                } catch {
                    return .failure(error)
                }
            }
            log.debug("Stopped looking: the task was cancelled")
            return .failure(.cancelled)
        }
        return try outcome.get()
    }

    /// The location a search found with `step`, or nil to keep looking.
    private func take(_ step: LocationSearch.Step) throws(PlacesError) -> Location? {
        switch step {
        case .found(let location):
            log.info("Found the location")
            return location
        case .rough(let isBest):
            log.debug("Kept looking: a location was rougher than the precision needs (best so far: \(isBest))")
        case .stale:
            log.debug("Left out a location older than the maximum age")
        case .unavailable:
            log.debug("The location is unavailable for now")
        case .authorizationChanged(let authorization) where !authorization.allowsUpdates:
            log.warning("Stopped looking: permission changed to \(public: authorization.logName)")
            throw .notAuthorized(authorization.access)
        case .authorizationChanged(let authorization):
            log.notice("Location permission changed to \(public: authorization.logName)")
        }
        return nil
    }

    /// The best location a search kept, when it ended without one good enough for `reason`.
    private func fallBack(on search: LocationSearch, reason: StaticString) throws(PlacesError) -> Location {
        guard let best = search.best else {
            log.error("Couldn't find the location: \(public: reason)")
            throw .locationUnavailable
        }
        log.notice("Fell back to the most accurate location so far, rougher than wanted: \(public: reason)")
        return best
    }
}
