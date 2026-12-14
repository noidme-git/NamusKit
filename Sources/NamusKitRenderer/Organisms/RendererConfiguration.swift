import Foundation
import NamusKitCore
import NamusKitLanguage
import NamusKitRealtime

/// What an app gives the renderer besides its validated definitions: what it draws, what it may do, and where its
/// words, data, links, backends, permissions, share sheet, network state, kept state, clock and log come from.
///
/// Every part has a default that fails closed: no capability is allowed, no data source has data, no in-app link
/// opens, no request reaches a backend, no permission is asked for, nothing is shared, the device is assumed online,
/// and no state is kept between runs, until the app says otherwise.
///
/// ```swift
/// let configuration = RendererConfiguration(
///     adapters: adapters,
///     capabilities: CapabilityPolicy(allowing: ["link.open"]),
///     strings: BundleStringTable(bundle: .main),
///     inAppLinks: RouteLinkOpener(appModel),
///     keptState: UserDefaultsKeyValueStore(),
///     log: log
/// )
/// ```
public struct RendererConfiguration: Sendable {
    /// The components and native screens the renderer draws.
    public var adapters: ComponentAdapters
    /// The capabilities the app's Swift allows its definitions to use.
    public var capabilities: CapabilityPolicy
    /// Where the app's words come from.
    public var strings: any StringTable
    /// Where screens' data comes from.
    public var data: any DataSourceLoader
    /// What opens a link that leads inside the app, such as a ``RouteLinkOpener``; nil to refuse such links.
    public var inAppLinks: (any InAppLinkOpener)?
    /// What sends requests to the app's backends, for `api.send` and the app's signed remote settings; nil to refuse
    /// `api.send` and keep every setting at its bundled default.
    public var backends: (any BackendClient)?
    /// What asks the person for system permissions; nil to refuse `permission.request` and every capability that
    /// declares a permission.
    public var permissions: (any PermissionRequester)?
    /// What shows the system share sheet; nil to refuse `share.show`.
    public var sharing: (any SharePresenter)?
    /// What tells the renderer whether the device is online, which formulas read as `env.isOnline`; nil assumes it's
    /// online, as `env.isOnline` is also read until the monitor's first report, since the language types it as a value
    /// that's always there.
    public var network: (any NetworkMonitor)?
    /// Where app state declared `persist` is kept between runs; nil to keep nothing. The ``HostedApp`` running the
    /// app erases it through its data wipe step (``HostedApp/register(into:)``).
    public var keptState: (any KeyValueStore)?
    /// The key the kept state is kept under in ``keptState``; nil to let the ``HostedApp`` choose one: from the
    /// module's identifier and folder for an ``AppHostModule``, so a data wipe knows it before the app loads, or else
    /// from the app's identifier.
    public var keptStateKey: String?
    /// The bounds the renderer holds the running app to.
    public var limits: RendererLimits
    /// The app's clock, as a stopwatch: `env.now` moves on with it, and repeated log lines are spaced on it.
    public var stopwatch: Stopwatch
    /// The moment the stopwatch started at, which `env.now` counts from.
    public var startDate: Date
    /// Where the renderer writes, under "renderer" and its parts, and where NamusKitUI's views write, under "ui".
    public var log: Log
    /// A random number from 0 up to 1 each time the run needs one, as for the jitter of a retry of the remote settings;
    /// the system's. The renderer's tests give a fixed one.
    var randomUnit: @Sendable () -> Double = { Double.random(in: 0..<1) }

    /// A configuration.
    ///
    /// - Parameters:
    ///   - adapters: The components and native screens the renderer draws; its standard components by default.
    ///   - capabilities: The capabilities the app's Swift allows; none by default.
    ///   - strings: Where the app's words come from; the main bundle's compiled String Catalog by default.
    ///   - data: Where screens' data comes from; by default no source has any, and each shows its failed slot.
    ///   - inAppLinks: What opens links that lead inside the app; none by default.
    ///   - backends: What sends requests to the app's backends; none by default.
    ///   - permissions: What asks the person for system permissions; none by default.
    ///   - sharing: What shows the share sheet; none by default.
    ///   - network: What reports whether the device is online, such as NamusKitRealtime's `SystemNetworkMonitor`;
    ///     none by default.
    ///   - keptState: Where app state declared `persist` is kept; nowhere by default.
    ///   - keptStateKey: The key it's kept under; one the ``HostedApp`` chooses by default.
    ///   - limits: The run-time bounds.
    ///   - clock: The app's clock. Tests pass one they move by hand.
    ///   - startDate: The moment the clock starts at, which `env.now` counts from.
    ///   - log: Where the renderer and NamusKitUI's views write.
    public init(
        adapters: ComponentAdapters = ComponentAdapters(),
        capabilities: CapabilityPolicy = .allowingNothing,
        strings: any StringTable = BundleStringTable(bundle: .main),
        data: any DataSourceLoader = InMemoryDataSources(),
        inAppLinks: (any InAppLinkOpener)? = nil,
        backends: (any BackendClient)? = nil,
        permissions: (any PermissionRequester)? = nil,
        sharing: (any SharePresenter)? = nil,
        network: (any NetworkMonitor)? = nil,
        keptState: (any KeyValueStore)? = nil,
        keptStateKey: String? = nil,
        limits: RendererLimits = .standard,
        clock: some Clock<Duration> = ContinuousClock(),
        startDate: Date = .now,
        log: Log = .disabled
    ) {
        self.adapters = adapters
        self.capabilities = capabilities
        self.strings = strings
        self.data = data
        self.inAppLinks = inAppLinks
        self.backends = backends
        self.permissions = permissions
        self.sharing = sharing
        self.network = network
        self.keptState = keptState
        self.keptStateKey = keptStateKey
        self.limits = limits
        stopwatch = Stopwatch(clock)
        self.startDate = startDate
        self.log = log
    }
}
