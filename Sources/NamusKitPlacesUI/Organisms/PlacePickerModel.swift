import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitUI
import Observation

/// The model behind a place picker: where the person is, no more precisely than the picker's precision, the places the
/// app's search offers near them, and what they pick.
///
/// - **Where the person is.** ``start()`` finds the location when the person already lets the app have it, and
///   follows their permission from then on: when they grant it, the picker finds the location; when they take it
///   away, the picker forgets it. ``currentLocation`` is coarsened to ``precision``, and ``currentRegion`` is the
///   circle it may be anywhere in, for the app's own map to draw. The model never asks for permission by itself: call
///   ``requestPermission()`` from the person's tap.
/// - **Places.** The app's ``PlaceSearch`` gives the places nearby as the picker appears, and those matching
///   ``searchText`` a short pause after the person stops typing. A search the person has typed past is cancelled, and
///   its results are dropped if they come anyway. ``summaries`` shows each as NamusKitUI's `PlaceSummary`, with its
///   distance rounded honestly for the precision.
/// - **Picking.** ``chooseCurrentLocation()`` or ``choosePlace(_:)`` sets ``choice``, for the app to send or save.
///
/// ```swift
/// struct SendLocationScreen: View {
///     @State private var picker: PlacePickerModel
///
///     var body: some View {
///         List {
///             if picker.currentLocation != nil {
///                 Button("Send your current location") { picker.chooseCurrentLocation() }
///             }
///             ForEach(picker.summaries) { place in
///                 Button { picker.choosePlace(place.id) } label: { PlaceRow(place) }
///             }
///         }
///         .searchable(text: $picker.searchText)
///         .task { await picker.start() }
///         .onDisappear { picker.stop() }
///         .onChange(of: picker.choice) { _, choice in if let choice { send(choice) } }
///     }
/// }
/// ```
///
/// The model logs under "places-ui.picker": appearing, permission, locating, searching, results and picks, with place
/// identifiers only redacted; never a location, a place's name or address, or what was typed.
@MainActor
@Observable
public final class PlacePickerModel {
    // MARK: What the screen shows

    /// What the person lets the app know about where they are, as the picker last read it.
    public internal(set) var permission: PermissionStatus = .notDetermined

    /// Where the person is, coarsened to ``precision``; nil until it's found, after the precision gets finer, and once
    /// the person takes the permission away.
    public internal(set) var currentLocation: Location?

    /// Whether the picker is finding the location now.
    public internal(set) var isLocating = false

    /// Why the location couldn't be found the last time; nil once it is.
    public internal(set) var locationError: PlacesUIError?

    /// The places the app's search gave for the latest search, each once, in its order.
    public internal(set) var places: [Place] = []

    /// Whether a search is on its way, its pause included.
    public internal(set) var isSearching = false

    /// Why the latest search failed; nil once one succeeds.
    public internal(set) var searchError: PlacesUIError?

    /// What the person picked; nil until they pick.
    public internal(set) var choice: PlaceChoice?

    /// How precise the person's location is, here and in what the search is told. A coarser one coarsens the
    /// location at once; a finer one finds it again.
    public var precision: LocationPrecision {
        didSet { precisionChanged(from: oldValue) }
    }

    /// What the person typed in the search field; empty for places nearby. A change searches after the pause.
    public var searchText = "" {
        didSet { searchTextChanged(from: oldValue) }
    }

    /// The places as NamusKitUI's place views show them, with distances rounded for the precision.
    public var summaries: [PlaceSummary] {
        places.map { PlaceSummary($0, distance: distance(to: $0)) }
    }

    /// The circle the person may be anywhere in: around ``currentLocation``, as wide as its accuracy. For the app's
    /// map to draw, instead of a pin that would look exact.
    public var currentRegion: Region? {
        currentLocation.map { Region(center: $0.coordinate, radius: $0.accuracy) }
    }

    /// How far `place` is from the person, rounded for the precision, or more coarsely when their location was
    /// measured more roughly than that, as with Precise Location off; nil while their location isn't known.
    public func distance(to place: Place) -> ApproximateDistance? {
        currentLocation.map { ApproximateDistance(from: $0, to: place.coordinate, precision: precision) }
    }

    // MARK: Dependencies

    let source: any LocationSource
    let locator: Locator
    let search: any PlaceSearch
    let searchDelay: Duration
    let locationTimeout: Duration
    let stopwatch: Stopwatch
    let log: Log

    // MARK: Work under way

    enum TaskKey: Hashable, Sendable {
        case permission
        case search
        case locate
    }

    @ObservationIgnored let tasks = OwnedTasks<TaskKey>()
    @ObservationIgnored var isStarted = false
    /// Counts searches, so the results of one the person typed past are dropped.
    @ObservationIgnored var searchID = 0
    /// Counts the times the location is looked for, so one replaced, or one the picker stopped, is dropped.
    @ObservationIgnored var locateID = 0

    /// Creates a picker. It reads nothing until ``start()``.
    ///
    /// - Parameters:
    ///   - source: Where locations come from: NamusKitPlaces' `SystemLocationSource` in the app.
    ///   - search: The app's search for places.
    ///   - precision: How precise the person's location is; a district's by default, the coarsest.
    ///   - searchDelay: How long the person pauses typing before the search goes; 300 ms by default.
    ///   - locationTimeout: How long to look for a location good enough for the precision; 15 seconds by default.
    ///   - clock: The clock the pause and the timeout run on. Tests pass one they move by hand.
    ///   - now: The date, to tell how old a location is. Tests pass their clock's date.
    ///   - log: Where the model writes what it does, under "places-ui.picker"; nothing by default.
    public init(
        source: any LocationSource,
        search: any PlaceSearch,
        precision: LocationPrecision = .district,
        searchDelay: Duration = .milliseconds(300),
        locationTimeout: Duration = .seconds(15),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        var log = log
        log.category = "places-ui.picker"
        self.source = source
        self.search = search
        self.precision = precision
        self.searchDelay = max(searchDelay, .zero)
        self.locationTimeout = locationTimeout
        self.log = log
        stopwatch = Stopwatch(clock)
        locator = Locator(source: source, clock: clock, now: now, log: log)
    }

    // MARK: Running

    /// Reads the permission and follows it, finds the location if the person allows it, and searches for places
    /// nearby. Returns once the first search is done. Calling it again while it runs does nothing.
    ///
    /// Call it as the picker appears, from SwiftUI's `task`.
    public func start() async {
        guard !isStarted else {
            log.debug("Started already")
            return
        }
        isStarted = true
        log.notice("The place picker appeared at \(public: precision.rawValue) precision")
        let authorization = await source.authorization
        guard isStarted else {
            log.debug("Went away while the permission was read: not following it")
            return
        }
        followPermission(from: authorization)
        applyPermission(authorization)
        if authorization.allowsUpdates {
            await locate()
            // Once the location is found, the locating searched near it.
            guard currentLocation == nil else { return }
        } else {
            log.debug("Not finding the location: permission is \(public: authorization.access.logName)")
        }
        guard isStarted else { return }
        await runSearch(id: nextSearchID(), query: trimmedSearchText, near: currentLocation)
    }

    /// Stops following the permission and cancels every search and timer; a start still reading the permission ends
    /// there. What the picker shows stays; ``start()`` follows again.
    public func stop() {
        guard isStarted else { return }
        isStarted = false
        searchID += 1
        locateID += 1
        isSearching = false
        isLocating = false
        tasks.cancelAll()
        log.notice("The place picker went away")
    }

    // MARK: Permission and location

    /// Asks the person to let the app have their location while it's in use, then finds it if they do. Call it from
    /// their tap: the system asks once, and after that only Settings changes the answer.
    ///
    /// It's named for the ``permission`` the screen shows, NamusKitUI's word; NamusKitPlaces calls what it asks for
    /// authorization, and its errors and end reasons keep that word.
    public func requestPermission() async {
        log.info("Asking for location permission")
        let authorization = await locator.requestAuthorization(.whileInUse)
        applyPermission(authorization)
        if authorization.allowsUpdates {
            await locate()
        } else {
            refuseLocating(.notAuthorized(authorization.access))
        }
    }

    /// Finds where the person is, at ``precision``, and searches again near it. Asks for permission first when the
    /// app hasn't asked yet, so call it from the person's tap, such as a "Use my location" button.
    ///
    /// It returns once the location is found, and the places near it searched for, or once it can't be found. The
    /// work runs as the picker's own: ``stop()`` cancels it, and a change of ``precision`` meanwhile is applied to
    /// what it finds, so the location never shows more precisely than the picker does.
    public func locate() async {
        var task = startLocating()
        while true {
            let current = task
            await withTaskCancellationHandler {
                await current.value
            } onCancel: {
                current.cancel()
            }
            // A finer precision meanwhile looks again: wait for that search too.
            guard let next = tasks.task(for: .locate), next != current else { return }
            task = next
        }
    }

    /// Looks for the location as the picker's own work, replacing a search under way, which is dropped.
    @discardableResult
    func startLocating() -> Task<Void, Never> {
        locateID += 1
        let id = locateID
        // Set here, not in the task: a task stopped before it runs must not show the picker locating.
        isLocating = true
        let task = Task<Void, Never> { [weak self] in await self?.findLocation(id: id) }
        tasks.run(.locate, task)
        return task
    }

    /// Finds the location for the search `id`, and shows it at the precision the picker has once it's found:
    /// coarsened when the precision got coarser meanwhile, and looked for again when it got finer.
    private func findLocation(id: Int) async {
        guard id == locateID else { return }
        let asked = precision
        log.info("Finding the location at \(public: asked.rawValue) precision")
        let result: Result<Location, PlacesError>
        do {
            result = .success(try await locator.currentLocation(precision: asked, timeout: locationTimeout))
        } catch {
            result = .failure(error)
        }
        guard id == locateID else {
            log.debug("Dropped a location found for an earlier request")
            return
        }
        guard !asked.isCoarser(than: precision) else {
            log.debug("Looking again: the precision got finer while the location was found")
            startLocating()
            return
        }
        isLocating = false
        switch result {
        case .success(let found):
            if precision != asked {
                log.debug("Coarsened the location found: the precision got coarser meanwhile")
            }
            currentLocation = found.coarsened(to: precision)
            locationError = nil
            log.info("Found the location")
            // Searched here rather than as a task of its own, so the locating returns once the places are in.
            guard isStarted else { return }
            tasks.cancel(.search)
            await runSearch(id: nextSearchID(), query: trimmedSearchText, near: currentLocation)
        case .failure(let error):
            let failure = PlacesUIError(error)
            locationError = failure
            if failure.isRefusal {
                log.warning("Didn't find the location: \(failure)")
            } else {
                log.error("Couldn't find the location: \(failure)")
            }
        }
    }

    func refuseLocating(_ refusal: PlacesUIError) {
        locationError = refusal
        log.warning("Didn't find the location: \(refusal)")
    }

    /// Follows the person's permission after `initial`, finding the location when they grant it and forgetting it
    /// when they take it away.
    func followPermission(from initial: LocationAuthorization) {
        let updates = source.authorizationUpdates()
        tasks.run(.permission, Task { [weak self] in
            var last = initial
            for await authorization in updates where authorization != last {
                last = authorization
                guard let self else { return }
                self.permissionChanged(to: authorization)
            }
        })
    }

    func permissionChanged(to authorization: LocationAuthorization) {
        // A change that came as the picker stopped is the next start's to read.
        guard isStarted else { return }
        log.notice("Location permission changed to \(public: authorization.access.logName)")
        let couldLocate = permission == .authorized || permission == .limited
        applyPermission(authorization)
        if authorization.allowsUpdates {
            // A locating under way asked for the permission itself, and carries on with it.
            guard !isLocating, !couldLocate || currentLocation == nil else { return }
            startLocating()
        } else {
            locateID += 1
            tasks.cancel(.locate)
            isLocating = false
            if currentLocation != nil {
                log.notice("Forgot the location: permission was taken away")
            }
            currentLocation = nil
            if case .currentLocation = choice {
                choice = nil
            }
            locationError = .notAuthorized(authorization.access)
        }
    }

    func applyPermission(_ authorization: LocationAuthorization) {
        let status = PermissionStatus(authorization)
        guard status != permission else { return }
        permission = status
        log.debug("Permission shows as \(public: authorization.access.logName)")
    }

    /// Applies a new precision to the location found, and to a search for it under way: a coarser one coarsens it
    /// at once, and the search coarsens what it finds; a finer one forgets the location and looks again, and a search
    /// under way looks again too.
    func precisionChanged(from old: LocationPrecision) {
        guard precision != old else { return }
        log.notice("Precision changed to \(public: precision.rawValue)")
        if case .currentLocation = choice {
            choice = nil
        }
        let isFiner = old.isCoarser(than: precision)
        let hadLocation = currentLocation != nil
        if let location = currentLocation {
            if isFiner {
                currentLocation = nil
                log.debug("Forgot the location already found: the precision got finer")
            } else {
                currentLocation = location.coarsened(to: precision)
                log.debug("Coarsened the location already found")
                searchAgain(after: .zero)
            }
        }
        // A search under way is replaced, as it looks no more precisely than the old precision.
        guard isFiner, isLocating || (hadLocation && isStarted) else { return }
        startLocating()
    }

    // MARK: Picking

    /// Picks where the person is, as ``currentLocation`` has it. Does nothing, but log it, while it isn't known.
    public func chooseCurrentLocation() {
        guard let currentLocation else {
            log.warning("Didn't pick the current location: it isn't known")
            return
        }
        choice = .currentLocation(currentLocation)
        log.info("Picked the current location at \(public: precision.rawValue) precision")
    }

    /// Picks the place `id` from ``places``. Does nothing, but log it, for a place the picker doesn't list.
    public func choosePlace(_ id: Place.ID) {
        guard let place = places.first(where: { $0.id == id }) else {
            log.warning("Didn't pick place \(redacted: id): the picker doesn't list it")
            return
        }
        choice = .place(place)
        log.info("Picked place \(redacted: id)")
    }
}
