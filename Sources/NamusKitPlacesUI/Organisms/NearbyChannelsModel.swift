import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitUI
import Observation

/// The model behind nearby channels: the geohash cells around the person for a radius, found from their location no
/// more precisely than the cells need, and kept up to date as they move.
///
/// - **Channels.** ``channels`` are the cell the person is in, first, and the eight around it, of the length whose
///   cells are at least ``radius`` across, so together they hold everyone within the radius. Subscribe to all of them
///   and post to ``currentChannel``. The whole block of nine is always given, never only the cells the radius touches,
///   which would tell where in their cell the person is.
/// - **As little location as it takes.** The model finds the location at the coarsest precision that still puts it in
///   the right cell: a district's for cells of 5 characters or fewer, a neighbourhood's for 6, exact only for smaller
///   ones.
/// - **Up to date.** ``start()`` finds the channels when the person already lets the app have their location, again
///   every refresh interval while the screen shows them, and when they grant the permission. When they take it away,
///   the channels go. The model never asks for permission by itself: call ``requestPermission()`` from their tap.
///
/// ```swift
/// struct NearbyScreen: View {
///     @State private var nearby: NearbyChannelsModel
///
///     var body: some View {
///         List(nearby.channels) { channel in
///             ChannelRow(title: channel.title, name: "#" + channel.geohash.rawValue)
///         }
///         .task { await nearby.start() }
///         .onDisappear { nearby.stop() }
///         .onChange(of: nearby.channels) { _, channels in relays.subscribe(to: channels.map(\.geohash.rawValue)) }
///     }
/// }
/// ```
///
/// The model logs under "places-ui.channels": appearing, permission, the radius, the precision used and how many
/// channels; never a location, a geohash, or whether the person moved.
@MainActor
@Observable
public final class NearbyChannelsModel {
    // MARK: What the screen shows

    /// The channels around the person: their own cell first, then the others in the order of `Geohash.Direction`.
    /// Empty until the location is found, and once the permission is taken away.
    public internal(set) var channels: [NearbyChannel] = []

    /// What the person lets the app know about where they are, as the model last read it.
    public internal(set) var permission: PermissionStatus = .notDetermined

    /// Whether the model is finding the location now.
    public internal(set) var isLocating = false

    /// Why the channels couldn't be found the last time; nil once they are.
    public internal(set) var locationError: PlacesUIError?

    /// How far around the person the channels reach. Change it with ``setRadius(_:)``.
    public internal(set) var radius: Distance

    /// The channel of the cell the person is in: the one to post to.
    public var currentChannel: NearbyChannel? {
        channels.first(where: \.isCurrent)
    }

    // MARK: Dependencies

    let source: any LocationSource
    let locator: Locator
    let refreshInterval: Duration?
    let locationTimeout: Duration
    let stopwatch: Stopwatch
    let log: Log

    // MARK: Work under way

    enum TaskKey: Hashable, Sendable {
        case permission
        case refreshing
        case refresh
    }

    @ObservationIgnored let tasks = OwnedTasks<TaskKey>()
    @ObservationIgnored var isStarted = false
    /// Counts the times the channels are found, so a slower one for an older radius is dropped.
    @ObservationIgnored var refreshID = 0
    /// How many ``requestPermission()`` calls are asking, or finding the channels with the answer. The answer reaches
    /// the permission the model follows too, which leaves the channels to the ask: one grant, one search.
    @ObservationIgnored var asking = 0
    /// How many of the person's requests for permission are under way: each finds the channels itself, so a grant the
    /// permission's updates report meanwhile doesn't find them again and drop what the request finds.
    @ObservationIgnored var permissionRequests = 0

    /// Creates a model. It reads nothing until ``start()``.
    ///
    /// - Parameters:
    ///   - source: Where locations come from: NamusKitPlaces' `SystemLocationSource` in the app.
    ///   - radius: How far around the person the channels reach; a kilometre by default.
    ///   - refreshInterval: How often to find the channels again while the screen shows them; 5 minutes by default,
    ///     and nil never to, but on ``refresh()``.
    ///   - locationTimeout: How long to look for a location good enough for the cells; 15 seconds by default.
    ///   - clock: The clock the refreshes and the timeout run on. Tests pass one they move by hand.
    ///   - now: The date, to tell how old a location is. Tests pass their clock's date.
    ///   - log: Where the model writes what it does, under "places-ui.channels"; nothing by default.
    /// - Precondition: `radius` is finite and longer than zero, and so is `refreshInterval` when there's one.
    public init(
        source: any LocationSource,
        radius: Distance = .kilometers(1),
        refreshInterval: Duration? = .seconds(5 * 60),
        locationTimeout: Duration = .seconds(15),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        precondition(ChannelCover.isRadius(radius), "Nearby channels reach a finite distance longer than zero.")
        precondition(refreshInterval.map { $0 > .zero } ?? true, "Channels are found again after longer than zero.")
        var log = log
        log.category = "places-ui.channels"
        self.source = source
        self.radius = radius
        self.refreshInterval = refreshInterval
        self.locationTimeout = locationTimeout
        self.log = log
        stopwatch = Stopwatch(clock)
        locator = Locator(source: source, clock: clock, now: now, log: log)
    }

    // MARK: Running

    /// Reads the permission and follows it, finds the channels if the person allows it, and finds them again every
    /// refresh interval until ``stop()``. Returns once the first are found. Calling it again while it runs does
    /// nothing.
    ///
    /// Call it as the screen appears, from SwiftUI's `task`.
    public func start() async {
        guard !isStarted else {
            log.debug("Started already")
            return
        }
        isStarted = true
        log.notice("Nearby channels appeared, for a radius of \(radius.meters) m")
        let authorization = await source.authorization
        guard isStarted else {
            log.debug("Went away while the permission was read: not following it")
            return
        }
        followPermission(from: authorization)
        applyPermission(authorization)
        if authorization.allowsUpdates {
            await refresh()
        } else {
            log.debug("Not finding the channels: permission is \(public: authorization.access.logName)")
        }
        scheduleRefreshes()
    }

    /// Stops following the permission and the location; a start still reading the permission ends there. The channels
    /// stay; ``start()`` follows again.
    public func stop() {
        guard isStarted else { return }
        isStarted = false
        refreshID += 1
        isLocating = false
        tasks.cancelAll()
        log.notice("Nearby channels went away")
    }

    /// Asks the person to let the app have their location while it's in use, then finds the channels if they do.
    /// Call it from their tap: the system asks once, and after that only Settings changes the answer.
    ///
    /// It's named for the ``permission`` the screen shows, NamusKitUI's word; NamusKitPlaces calls what it asks for
    /// authorization, and its errors and end reasons keep that word.
    public func requestPermission() async {
        log.info("Asking for location permission")
        asking += 1
        defer { asking -= 1 }
        permissionRequests += 1
        defer { permissionRequests -= 1 }
        let authorization = await locator.requestAuthorization(.whileInUse)
        applyPermission(authorization)
        if authorization.allowsUpdates {
            await refresh()
        } else {
            locationError = .notAuthorized(authorization.access)
            log.warning("Didn't find the channels: \(PlacesUIError.notAuthorized(authorization.access))")
        }
    }

    /// Changes how far the channels reach, and finds them again for it. A radius that isn't finite and longer than
    /// zero is refused, and logged.
    public func setRadius(_ radius: Distance) {
        guard ChannelCover.isRadius(radius) else {
            log.warning("Didn't change the radius: it isn't a finite distance longer than zero")
            return
        }
        guard radius != self.radius else { return }
        self.radius = radius
        log.notice("The radius changed to \(radius.meters) m")
        guard isStarted, permission.allowsUse else { return }
        tasks.run(.refresh, Task { [weak self] in await self?.refresh() })
    }

    /// Finds the person's location, no more precisely than the cells need, and the channels around it. Asks for
    /// permission first when the app hasn't asked yet, so call it on its own only from the person's tap.
    public func refresh() async {
        refreshID += 1
        let id = refreshID
        let radius = radius
        let precision = ChannelCover.precision(forCellLength: ChannelCover.cellLength(for: radius))
        isLocating = true
        log.info("Finding the channels at \(public: precision.rawValue) precision")
        let result: Result<Location, PlacesError>
        do {
            result = .success(try await locator.currentLocation(precision: precision, timeout: locationTimeout))
        } catch {
            result = .failure(error)
        }
        guard id == refreshID else {
            log.debug("Dropped a location found for an earlier request")
            return
        }
        isLocating = false
        switch result {
        case .success(let location):
            let length = ChannelCover.cellLength(for: radius, atLatitude: location.coordinate.latitude)
            let found = ChannelCover.channels(around: location.coordinate, length: length)
            channels = found
            locationError = nil
            log.info("Found \(found.count) channels of \(length) characters")
        case .failure(let placesError):
            let failure = PlacesUIError(placesError)
            locationError = failure
            if failure.isRefusal {
                log.warning("Didn't find the channels: \(failure)")
            } else {
                log.error("Couldn't find the channels: \(failure)")
            }
        }
    }

    // MARK: Following

    /// Finds the channels again every refresh interval while the model runs.
    func scheduleRefreshes() {
        guard isStarted, let interval = refreshInterval else { return }
        tasks.run(.refreshing, Task { [weak self, stopwatch] in
            while !Task.isCancelled {
                do {
                    try await stopwatch.sleep(for: interval)
                } catch {
                    return
                }
                guard let self else { return }
                guard self.permission.allowsUse else {
                    self.log.debug("Skipped a refresh: the app may not have the location")
                    continue
                }
                self.log.debug("Refreshing the channels after \(interval)")
                await self.refresh()
            }
        })
    }

    /// Follows the person's permission after `initial`, finding the channels when they grant it and forgetting them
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
        // A change that came as the model stopped is the next start's to read.
        guard isStarted else { return }
        log.notice("Location permission changed to \(public: authorization.access.logName)")
        let couldLocate = permission.allowsUse
        applyPermission(authorization)
        if authorization.allowsUpdates {
            // One search at a time: an ask finds the channels with the answer it gets, and a search under way goes on
            // with the permission as it is now.
            guard asking == 0, !isLocating else {
                log.debug("Left finding the channels to the ask or search under way")
                return
            }
            guard !couldLocate || channels.isEmpty else { return }
            guard permissionRequests == 0 else {
                log.debug("Not finding the channels for the grant again: the request for it finds them")
                return
            }
            tasks.run(.refresh, Task { [weak self] in await self?.refresh() })
        } else {
            refreshID += 1
            isLocating = false
            if !channels.isEmpty {
                log.notice("Forgot the channels: permission was taken away")
            }
            channels = []
            locationError = .notAuthorized(authorization.access)
        }
    }

    func applyPermission(_ authorization: LocationAuthorization) {
        let status = PermissionStatus(authorization)
        guard status != permission else { return }
        permission = status
        log.debug("Permission shows as \(public: authorization.access.logName)")
    }
}
