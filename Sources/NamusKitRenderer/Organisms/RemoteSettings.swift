import Foundation
import NamusKitCore
import NamusKitLanguage

/// The app's signed remote settings while it runs: fetched from the endpoint its settings file names, through the
/// app's ``BackendClient``, checked by NamusKitLanguage's `SettingsVerifier`, and applied in place of the bundled
/// defaults until they expire.
///
/// A payload is fetched when the app first shows, and again each time the settings' `refresh` has passed while it
/// shows. One that's refused as a whole (badly signed, for another app, expired, or older than the last accepted)
/// changes nothing; the values in force stay. The newest accepted payload is kept, as it came, in the store the app
/// keeps state in, under a key of its own that a data wipe leaves alone: read back at the next run, it's checked
/// again and used until it expires, and its sequence keeps an older payload, replayed or left on disk, from rolling
/// a setting back. Once a payload's expiry passes, every setting goes back to its bundled default until a newer one
/// arrives.
///
/// It writes under "renderer.settings": at debug each fetch; at notice the settings applied, by count, and their
/// expiry; at warning a fetch or a payload that failed, with the error's summary. Never a value.
@MainActor
final class RemoteSettings {
    private let app: ValidatedApp
    private let remote: SettingsDefinition.Remote
    private let client: any BackendClient
    private let verifier: SettingsVerifier
    private let store: (any KeyValueStore)?
    private let storeKey: String?
    private let stopwatch: Stopwatch
    private let startDate: Date
    private let deadline: Duration
    private let log: Log
    private let apply: @MainActor ([Identifier: Value]) -> Void

    /// The sequence of the newest payload accepted; nil before one is.
    private(set) var sequence: Int?
    /// When the next fetch is due, as a reading of the app's clock.
    private var nextFetch: Duration = .zero
    private var fetching: Task<Void, Never>?
    private var expiring: Task<Void, Never>?

    /// The remote settings of `app`, fetched through `client`, applied through `apply`; nil when its settings file
    /// lets nothing change remotely.
    ///
    /// - Parameters:
    ///   - store: Where the newest accepted payload is kept between runs; nil to keep it only while the app runs.
    ///   - storeKey: The key it's kept under.
    ///   - deadline: How long a fetch may take when the endpoint declares no `timeout`.
    ///   - apply: Puts the accepted values in place of the defaults; empty puts every default back.
    init?(
        app: ValidatedApp,
        client: any BackendClient,
        store: (any KeyValueStore)?,
        storeKey: String?,
        stopwatch: Stopwatch,
        startDate: Date,
        deadline: Duration,
        log: Log,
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
        self.deadline = app.endpoint(named: remote.endpoint)?.timeout ?? deadline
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
        guard let verified = try? verifier.verify(envelope, at: now, lastSequence: sequence) else {
            log.debug("The kept remote settings no longer apply")
            return
        }
        accept(verified)
    }

    /// Fetches the settings when they're due, and again each time `refresh` passes, until ``stop()``.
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

    /// Fetches the payload once, and applies it when it's accepted.
    func fetch() async {
        nextFetch = stopwatch.elapsed + remote.refresh
        guard let request = BackendRequest(endpoint: remote.endpoint, arguments: [:], in: app) else {
            log.warning("Couldn't fetch the remote settings: their endpoint can't be reached")
            return
        }
        log.debug("Fetching the remote settings")
        let client = client
        do {
            let envelope = try await Deadline.run(within: deadline, on: stopwatch) { try await client.send(request) }
            let verified = try verifier.verify(envelope, at: now, lastSequence: sequence)
            accept(verified)
            if let store, let storeKey { store.save(envelope, to: storeKey) }
        } catch is CancellationError {
            return
        } catch {
            log.warning("Couldn't refresh the remote settings: \(error)")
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
