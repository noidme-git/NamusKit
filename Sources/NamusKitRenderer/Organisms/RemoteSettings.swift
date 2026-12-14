import Foundation
import NamusKitCore
import NamusKitLanguage

/// The app's signed remote settings while it runs: fetched from the endpoint its settings file names, through the
/// app's ``BackendClient``, checked by NamusKitLanguage's `SettingsVerifier`, and applied in place of the bundled
/// defaults until they expire.
///
/// A payload is fetched when the app first shows, and again each time the settings' `refresh` has passed since the
/// last fetch ended, but never sooner than the limits' `minimumSettingsRefresh`, however short a `refresh` the
/// definition gives. A fetch that fails is tried again after a wait that starts at 30 seconds and doubles with each
/// failure in a row, up to that refresh, through NamusKitCore's `Backoff`; up to half of each wait is taken away at
/// random, so the devices of an app whose fetches failed together don't all fetch again together. A client that stops
/// reading a payload longer than its endpoint allows, as ``APIBackendClient`` does, fails the fetch that way. A fetch
/// cut short as the app stopped showing is tried again as soon as it shows. One that's refused as a whole (longer than
/// its endpoint allows, badly signed, for another app, expired, or older than the last accepted) changes nothing; the
/// values in force stay. The newest accepted payload is kept, as it came, in the store the app keeps state in, under a
/// key of its own that a data wipe leaves alone: read back at the next run, it's checked again and used until it
/// expires, and its sequence keeps an older payload, replayed or left on disk, from rolling a setting back. Once a
/// payload's expiry passes, every setting goes back to its bundled default until a newer one arrives.
///
/// It writes under "renderer.settings": at debug each fetch, and a kept payload that expired; at notice the settings
/// applied, by count, and their expiry; at warning a fetch or a payload that failed, with the error's summary and when
/// it's tried again, and a kept payload refused for any reason but its age. Never a value.
@MainActor
final class RemoteSettings {
    /// The wait before trying a failed fetch again the first time, before jitter; it doubles with each failure in a
    /// row.
    static let firstRetry: Duration = .seconds(30)

    private let app: ValidatedApp
    private let remote: SettingsDefinition.Remote
    private let client: any BackendClient
    private let verifier: SettingsVerifier
    private let store: (any KeyValueStore)?
    private let storeKey: String?
    private let stopwatch: Stopwatch
    private let startDate: Date
    private let timeout: Duration
    /// How long after a fetch ends the next is due: the settings' `refresh`, held to the limits' minimum.
    private let interval: Duration
    /// The waits before trying a failed fetch again: from ``firstRetry`` up to the interval, with half jitter.
    private let retry: Backoff
    /// A random number from 0 up to 1 for each retry's jitter.
    private let randomUnit: @Sendable () -> Double
    private let log: Log
    private let apply: @MainActor ([Identifier: Value]) -> Void

    /// The sequence of the newest payload accepted; nil before one is.
    private(set) var sequence: Int?
    /// When the next fetch is due, as a reading of the app's clock.
    private(set) var nextFetch: Duration = .zero
    /// How many fetches in a row failed.
    private var failures = 0
    private var fetching: Task<Void, Never>?
    private var expiring: Task<Void, Never>?

    /// The remote settings of `app`, fetched through `client`, applied through `apply`; nil when its settings file
    /// lets nothing change remotely.
    ///
    /// - Parameters:
    ///   - store: Where the newest accepted payload is kept between runs; nil to keep it only while the app runs.
    ///   - storeKey: The key it's kept under.
    ///   - limits: How long a fetch may take when the endpoint declares no `timeout` (`loadTimeout`), and the shortest
    ///     time between fetches (`minimumSettingsRefresh`).
    ///   - randomUnit: A random number from 0 up to 1 for each retry's jitter.
    ///   - apply: Puts the accepted values in place of the defaults; empty puts every default back.
    init?(
        app: ValidatedApp,
        client: any BackendClient,
        store: (any KeyValueStore)?,
        storeKey: String?,
        stopwatch: Stopwatch,
        startDate: Date,
        limits: RendererLimits,
        log: Log,
        randomUnit: @escaping @Sendable () -> Double,
        apply: @escaping @MainActor ([Identifier: Value]) -> Void
    ) {
        guard let settings = app.settings, let remote = settings.remote,
              settings.values.values.contains(where: \.isRemote) else { return nil }
        self.app = app
        self.remote = remote
        self.client = client
        verifier = SettingsVerifier(app: app, log: log)
        self.store = store
        self.storeKey = storeKey
        self.stopwatch = stopwatch
        self.startDate = startDate
        timeout = limits.timeout(forEndpoint: remote.endpoint, in: app, otherwise: limits.loadTimeout)
        interval = max(remote.refresh, limits.minimumSettingsRefresh)
        retry = Backoff(initialDelay: Self.firstRetry, maximumDelay: interval)
        self.randomUnit = randomUnit
        var log = log
        log.category = "renderer.settings"
        self.log = log
        self.apply = apply
    }

    isolated deinit {
        fetching?.cancel()
        expiring?.cancel()
    }

    /// The moment the app's clock reads now.
    private var now: Date {
        startDate + stopwatch.elapsed
    }

    // MARK: Running

    /// Applies the payload kept from an earlier run while it's still valid.
    func restore() {
        guard let store, let storeKey, let envelope = store.load(storeKey) else { return }
        do {
            accept(try verifier.verify(envelope, at: now, lastSequence: sequence))
        } catch .settingsRejected(.expired) {
            log.debug("The kept remote settings expired")
        } catch {
            log.warning("Refused the kept remote settings: \(error)")
        }
    }

    /// Fetches the settings when they're due, and again each time they're due after, until ``stop()``.
    func start() {
        guard fetching == nil else { return }
        let stopwatch = stopwatch
        fetching = Task { [weak self] in
            while !Task.isCancelled {
                guard let due = self?.nextFetch, (try? await stopwatch.sleep(until: due)) != nil else { return }
                await self?.fetch()
            }
        }
    }

    /// Stops fetching while the app doesn't show. Values in force stay, and still expire.
    func stop() {
        fetching?.cancel()
        fetching = nil
    }

    /// Fetches the payload once, applies it when it's accepted, and sets when the next fetch is due: the interval after
    /// a fetch that ended, a growing wait after one that failed, and at once after one cut short.
    func fetch() async {
        guard let request = BackendRequest(endpoint: remote.endpoint, arguments: [:], in: app) else {
            nextFetch = stopwatch.elapsed + interval
            log.warning("Couldn't fetch the remote settings: their endpoint can't be reached")
            return
        }
        log.debug("Fetching the remote settings")
        let client = client
        do {
            let envelope = try await Deadline.run(
                within: timeout,
                on: stopwatch,
                orThrow: { $0 },
                { try await client.send(request) }
            )
            failures = 0
            nextFetch = stopwatch.elapsed + interval
            // The endpoint's own limit, which may be below the size the verifier holds every payload to.
            guard envelope.count <= request.maximumResponseBytes else {
                throw LanguageError.settingsRejected(.tooLarge)
            }
            let verified = try verifier.verify(envelope, at: now, lastSequence: sequence)
            accept(verified)
            if let store, let storeKey { store.save(envelope, to: storeKey) }
        } catch LanguageError.settingsRejected(let reason) {
            log.warning("Refused the fetched remote settings: \(public: reason.rawValue)")
        } catch {
            // Cut short as the app stopped showing: due at once when it shows again.
            if Task.isCancelled { return }
            failures += 1
            let wait = retry.delay(afterFailures: failures, randomUnit: randomUnit())
            nextFetch = stopwatch.elapsed + wait
            log.warning("Couldn't refresh the remote settings: \(error); trying again in \(wait)")
        }
    }

    // MARK: Applying

    /// Puts `verified` in force until its expiry.
    private func accept(_ verified: VerifiedSettings) {
        sequence = verified.sequence
        apply(verified.values)
        let until = verified.expiry.formatted(.iso8601)
        log.notice("Applied \(verified.values.count) remote setting(s), until \(public: until)")
        expiring?.cancel()
        let remaining = verified.expiry.timeIntervalSince(now)
        let expiry = stopwatch.elapsed + .milliseconds(Int64((max(remaining, 0) * 1_000).rounded(.up)))
        let stopwatch = stopwatch
        expiring = Task { [weak self] in
            guard (try? await stopwatch.sleep(until: expiry)) != nil, let self else { return }
            apply([:])
            log.notice("The remote settings expired: every setting is back to its default")
        }
    }
}
