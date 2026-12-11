import Foundation
import NamusKitApp
import NamusKitCore
import NamusKitLanguage

/// What an app gives the renderer besides its validated definitions: what it draws, what it may do, and where its
/// words, data, links, kept state, clock and log come from.
///
/// Every part has a default that fails closed: no capability is allowed, no data source has data, no in-app link
/// opens, and no state is kept between runs, until the app says otherwise.
///
/// ```swift
/// let configuration = RendererConfiguration(
///     adapters: adapters,
///     capabilities: CapabilityPolicy(allowing: ["link.open"]),
///     strings: BundleStringTable(bundle: .main),
///     inAppLinks: appModel,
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
    /// What opens a link that leads inside the app, such as NamusKitApp's `AppModel`; nil to refuse such links.
    public var inAppLinks: (any InAppLinkOpener)?
    /// Where app state declared `persist` is kept between runs; nil to keep nothing.
    public var keptState: (any KeyValueStore)?
    /// The key the kept state is kept under in ``keptState``; nil to key it by the app's identifier. An
    /// ``AppHostModule`` sets one from its own identifier and folder, so a data wipe knows it before the app loads.
    public var keptStateKey: String?
    /// The bounds the renderer holds the running app to.
    public var limits: RendererLimits
    /// The app's clock, as a stopwatch: `env.now` moves on with it, and repeated log lines are spaced on it.
    public var stopwatch: Stopwatch
    /// The moment the stopwatch started at, which `env.now` counts from.
    public var startDate: Date
    /// Where the renderer writes, under "renderer" and its parts, and where NamusKitUI's views write, under "ui".
    public var log: Log

    /// A configuration.
    ///
    /// - Parameters:
    ///   - adapters: The components and native screens the renderer draws; its standard components by default.
    ///   - capabilities: The capabilities the app's Swift allows; none by default.
    ///   - strings: Where the app's words come from; the main bundle's compiled String Catalog by default.
    ///   - data: Where screens' data comes from; by default no source has any, and each shows its failed slot.
    ///   - inAppLinks: What opens links that lead inside the app; none by default.
    ///   - keptState: Where app state declared `persist` is kept; nowhere by default.
    ///   - keptStateKey: The key it's kept under; by the app's identifier by default.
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
        self.keptState = keptState
        self.keptStateKey = keptStateKey
        self.limits = limits
        stopwatch = Stopwatch(clock)
        self.startDate = startDate
        self.log = log
    }
}

extension AppModel: InAppLinkOpener {
    /// Opens `url` through the app's route table, as a link the app opened itself: true when a route opened it or
    /// waits for start-up, false when the table refused it.
    public func openInApp(_ url: URL) async -> Bool {
        switch await open(url, from: .app) {
        case .opened, .deferred: true
        case .rejected: false
        }
    }
}
