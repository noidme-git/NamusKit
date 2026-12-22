import Foundation
import NamusKitCore
import NamusKitWire

/// Keeps the app's server up to date with the device token it sends push notifications to, uploading the token only
/// when it changes.
///
/// The system hands the app its device token at every launch, through the app delegate. Pass it on: the registration
/// turns it into lowercase hex, the form push services expect, and gives it to your uploader unless it's the token
/// last uploaded, even in an earlier launch.
///
/// ```swift
/// let push = PushRegistration(store: settings) { deviceToken in
///     try await api.send(.registerDevice(token: deviceToken))
/// } unregister: { deviceToken in
///     try await api.send(.unregisterDevice(token: deviceToken))
/// }
///
/// // In the app delegate:
/// func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
///     Task { try? await push.update(deviceToken: token) }
/// }
/// ```
///
/// An upload that fails is tried again the next time the token is handed in, or when you call ``uploadIfNeeded()``,
/// such as once the network is back. The registration logs tokens only redacted.
///
/// The registration saves the token it last uploaded, so a launch knows what an earlier one uploaded, and a data wipe
/// can have the server forget it before the system hands the token in again: give it a store only the app can read.
/// After its first read, the registration goes by what it uploaded itself, so a store that doesn't keep what's saved,
/// such as one protected while the device is locked, costs at most one upload of a token per launch.
public actor PushRegistration {
    /// The latest device token handed in, as lowercase hex; nil until one is.
    public private(set) var deviceToken: String?

    private let upload: @Sendable (String) async throws -> Void
    private let unregister: (@Sendable (String) async throws -> Void)?
    private let store: any KeyValueStore
    private let key: String
    /// The clock the wipe step's wait for the server is timed on.
    private let stopwatch: Stopwatch
    private let log: Log
    /// The call to the server under way, which other calls join or wait for.
    private var calling: (call: ServerCall, task: Task<Void, any Error>)?
    /// The tokens the server has, or has to forget, as saved; nil until they're read, once, at the first call that
    /// needs them.
    private var saved: SavedTokens?
    /// Counts wipes and forgets, so an upload that finishes after one doesn't note its token as uploaded.
    private var resets = 0
    /// Whether the wipe step is under way: no upload starts meanwhile.
    private var isRemoving = false
    /// How many times a call has waited for a call to the server under way, and the tests waiting for that count.
    private var joins = 0
    private var joinWatchers: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    /// A call that brings the server up to date with the device's tokens.
    private enum ServerCall: Equatable {
        /// Asks the server to forget a token a data wipe left.
        case forget(String)
        /// Sends the server the latest token.
        case upload(String)

        /// The token the call is about.
        var token: String {
            switch self {
            case .forget(let token), .upload(let token): token
            }
        }
    }

    /// Creates a registration.
    ///
    /// - Parameters:
    ///   - store: Where the registration saves the token it last uploaded, and those a data wipe still has the server
    ///     forget. Tokens identify the device to the app's server: give it a store only the app can read.
    ///   - key: The key they're saved under.
    ///   - clock: The clock the data-wipe step's wait for the server is timed on.
    ///   - log: Where the registration notes what it does, under the "notifications.push-registration" category:
    ///     tokens received, uploads skipped, joined, made and failed, and tokens forgotten. Tokens are redacted.
    ///   - upload: Sends the device token, as lowercase hex, to your server. Throw when it didn't get there, so it's
    ///     sent again later.
    ///   - unregister: Asks your server to forget a device token, so it stops sending pushes to it, when the app's
    ///     data is wiped; nil when the server has no such call, in which case the app should unregister for remote
    ///     notifications itself. Throw only when the server couldn't be asked, so it's asked again later, even in a
    ///     later launch; a server that doesn't know the token has nothing to forget. The app's data is wiped by then,
    ///     so make it work without the credentials a wipe erases.
    public init(
        store: any KeyValueStore,
        key: String = "notifications.device-token",
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled,
        upload: @escaping @Sendable (_ deviceToken: String) async throws -> Void,
        unregister: (@Sendable (_ deviceToken: String) async throws -> Void)? = nil
    ) {
        var log = log
        log.category = "notifications.push-registration"
        self.store = store
        self.key = key
        stopwatch = Stopwatch(clock)
        self.log = log
        self.upload = upload
        self.unregister = unregister
    }

    /// Takes the device token the system handed the app, and uploads it unless it's the token last uploaded.
    ///
    /// Call it from the app delegate's `application(_:didRegisterForRemoteNotificationsWithDeviceToken:)`. An empty
    /// token is ignored. Tokens a data wipe left go first, as ``uploadIfNeeded()`` says.
    ///
    /// - Throws: What the uploader threw, when the upload failed, or what `unregister` threw, when the server couldn't
    ///   be asked to forget a token a data wipe left.
    public func update(deviceToken token: Data) async throws {
        guard !token.isEmpty else {
            log.warning("Ignored an empty device token")
            return
        }
        let hex = Hex.encode(token)
        if hex != deviceToken {
            deviceToken = hex
            log.info("Got a new device token \(redacted: hex)")
        } else {
            log.debug("Got the same device token \(redacted: hex)")
        }
        try await uploadIfNeeded()
    }

    /// Brings the server up to date: asks it to forget the tokens a data wipe left, this launch's or an earlier
    /// one's, then uploads the latest device token if it isn't the one last uploaded, such as after an upload failed.
    ///
    /// No upload goes while the server still has to forget a token, so it can't forget one uploaded after the wipe.
    /// When a call of the same kind for the same token is under way, this waits for it instead of making it again.
    /// When the token changed during an upload, the newer one is uploaded after it.
    ///
    /// While the registration's data-wipe step runs, this only asks the server to forget.
    ///
    /// - Throws: What the uploader or `unregister` threw, when a call failed, and `CancellationError` when the calling
    ///   task is cancelled before a call starts.
    public func uploadIfNeeded() async throws {
        while let call = nextCall() {
            try Task.checkCancellation()
            if let calling {
                noteJoin()
                if calling.call == call {
                    switch call {
                    case .forget(let token): log.debug("Joined the request to forget \(redacted: token) under way")
                    case .upload(let token): log.debug("Joined the upload of \(redacted: token) under way")
                    }
                    try await calling.task.value
                } else {
                    // An older token is still on its way: let it finish, then send the newer one.
                    log.debug("Waiting for the upload of an older token before sending \(redacted: call.token)")
                    _ = try? await calling.task.value
                }
                continue
            }
            let task = Task { try await self.make(call) }
            calling = (call, task)
            try await task.value
        }
    }

    /// Forgets which token was uploaded, so the next one handed in, or ``uploadIfNeeded()``, uploads it again: for
    /// when the server has lost it, or the person signed in to another account.
    public func forgetUploadedToken() {
        resets += 1
        var saved = savedTokens()
        saved.uploaded = nil
        save(saved)
        log.info("Forgot which device token was uploaded: the next check uploads it again")
    }

    /// Adds the registration's step to a data wipe, with the copies kept on servers.
    ///
    /// The step stops the upload under way, forgets the tokens the registration knows of, the one an earlier launch
    /// uploaded and the one being uploaded included, so nothing is uploaded until the system hands the token in again,
    /// and asks the server to forget them through `unregister`, once the stopped upload has ended. It waits for the
    /// server up to `timeLimit`, on the registration's clock, then ends without failing, so a server that's slow or
    /// can't be reached never leaves the wipe pending: the calls carry on while the app runs, the tokens stay saved
    /// under the registration's key, which a later step that erases the store must leave, and a token the server
    /// couldn't be asked to forget is asked again before the next upload, the next time a token is handed in or
    /// ``uploadIfNeeded()`` is called, in this launch or a later one.
    ///
    /// The step bounds its own wait, so the wipe gives it no time limit of its own.
    ///
    /// - Parameters:
    ///   - registry: The registry to add the step to.
    ///   - timeLimit: The longest the step waits for the server: 10 seconds by default, so the server is usually asked
    ///     before the wipe's later phases erase what `unregister` may need, such as the app's credentials.
    public nonisolated func register(into registry: inout Registry, timeLimit: Duration = .seconds(10)) {
        registry.add(DataWipe.Step("push-registration") { [self] in
            await removeAll(waitingAtMost: timeLimit)
        })
    }

    // MARK: Calling the server

    /// The call to make now, or nil when the server is up to date, saying why: forgetting a token a wipe left comes
    /// before any upload.
    private func nextCall() -> ServerCall? {
        let saved = savedTokens()
        if unregister != nil, let token = saved.forgetting.first {
            return .forget(token)
        }
        guard !isRemoving else {
            log.debug("Not uploading: the device token is being forgotten")
            return nil
        }
        guard let token = deviceToken else {
            log.debug("Not uploading: there's no device token yet")
            return nil
        }
        guard saved.uploaded != token else {
            log.debug("The device token \(redacted: token) is up to date on the server")
            return nil
        }
        return .upload(token)
    }

    private func make(_ call: ServerCall) async throws {
        defer { calling = nil }
        switch call {
        case .forget(let token):
            try await forget(token)
        case .upload(let token):
            try await send(token)
        }
    }

    /// Uploads `token`, and notes it as uploaded once it got there.
    private func send(_ token: String) async throws {
        let resetsBefore = resets
        log.info("Uploading the device token \(redacted: token)")
        do {
            try await upload(token)
        } catch {
            log.error("Couldn't upload the device token \(redacted: token): \(error)")
            throw error
        }
        guard resets == resetsBefore else {
            log.debug("Uploaded \(redacted: token), but it was forgotten meanwhile: not counting it as uploaded")
            return
        }
        var saved = savedTokens()
        saved.uploaded = token
        save(saved)
        log.info("Uploaded the device token \(redacted: token)")
    }

    /// Asks the server to forget `token`, and stops keeping it once the server has.
    private func forget(_ token: String) async throws {
        guard let unregister else { return }
        do {
            try await unregister(token)
        } catch {
            log.error("Couldn't ask the server to forget the device token \(redacted: token): \(error)")
            throw error
        }
        var saved = savedTokens()
        saved.forgetting.removeAll { $0 == token }
        save(saved)
        log.info("Asked the server to forget the device token \(redacted: token)")
    }

    /// Stops the upload under way, forgets every token this registration knows of, and asks the server to forget
    /// them, waiting for it up to `timeLimit`; what the server couldn't be asked stays saved for the next call.
    private func removeAll(waitingAtMost timeLimit: Duration) async {
        isRemoving = true
        defer { isRemoving = false }
        resets += 1
        var saved = savedTokens()
        if unregister != nil {
            // The upload under way may get there all the same: the server forgets it once it has ended.
            var stopping: String?
            if let calling, case .upload(let token) = calling.call { stopping = token }
            let known = [saved.uploaded, deviceToken, stopping].compactMap(\.self)
            for token in known where !saved.forgetting.contains(token) {
                saved.forgetting.append(token)
            }
        }
        saved.uploaded = nil
        deviceToken = nil
        save(saved)
        if let calling, case .upload = calling.call {
            log.debug("Cancelling the upload under way before forgetting the device token")
            calling.task.cancel()
        }
        log.info("Forgot the device token")
        // Its own task, so the calls carry on when the step stops waiting; they go one at a time, a forget only once
        // the stopped upload has ended, so no upload reaches the server after it was asked to forget the token.
        let catchingUp = Task { try await self.uploadIfNeeded() }
        let stop: @Sendable (Deadline.Ending) -> any Error = { $0 }
        do {
            try await Deadline.run(within: timeLimit, on: stopwatch, orThrow: stop) {
                try await catchingUp.value
            }
        } catch Deadline.Ending.timedOut {
            log.notice("""
                Stopped waiting for the server after \(timeLimit): it's asked to forget the device token while the app \
                runs, and before the next upload, in any launch
                """)
        } catch {
            log.notice("The server is asked to forget the device token again before the next upload, in any launch")
        }
    }

    // MARK: Saving

    /// The tokens as saved, read from the store the first time.
    private func savedTokens() -> SavedTokens {
        if let saved { return saved }
        var read = SavedTokens()
        if let data = store.load(key) {
            if let tokens = SavedTokens(data: data) {
                read = tokens
            } else {
                log.warning("Couldn't read the device tokens saved before: they're replaced at the next change")
            }
        }
        log.debug("""
            Read the device tokens saved before: one uploaded: \(read.uploaded != nil), \
            for the server to forget: \(read.forgetting.count)
            """)
        saved = read
        return read
    }

    /// Keeps `tokens` as the registration's, and saves them, or removes what's saved when there's nothing to keep.
    private func save(_ tokens: SavedTokens) {
        saved = tokens
        if tokens.uploaded == nil, tokens.forgetting.isEmpty {
            store.remove(key)
        } else {
            store.save(tokens.data, to: key)
        }
    }

    // MARK: Watching, for tests

    private func noteJoin() {
        joins += 1
        let ready = joinWatchers.filter { $0.count <= joins }
        joinWatchers.removeAll { $0.count <= joins }
        for watcher in ready {
            watcher.continuation.resume()
        }
    }

    /// Returns once calls have waited for an upload under way `count` times in all.
    func waitForJoins(_ count: Int) async {
        guard joins < count else { return }
        await withCheckedContinuation { continuation in
            joinWatchers.append((count, continuation))
        }
    }
}

extension PushRegistration {
    /// The tokens a registration saves: the one it last uploaded, and those a data wipe still has the server forget.
    struct SavedTokens: Codable, Equatable {
        /// The token last uploaded, as lowercase hex; nil for none.
        var uploaded: String?
        /// The tokens the server has yet to forget, oldest first.
        var forgetting: [String] = []

        private static let format = EnvelopeFormat<SavedTokensVersion>()

        init(uploaded: String? = nil, forgetting: [String] = []) {
            self.uploaded = uploaded
            self.forgetting = forgetting
        }

        /// The tokens saved as `data`, or nil when it isn't tokens in a version this registration reads.
        init?(data: Data) {
            guard case .known(.first, let payload)? = try? Self.format.decode(data),
                  let tokens = try? JSONDecoder().decode(Self.self, from: payload) else { return nil }
            self = tokens
        }

        /// The tokens as saved.
        var data: Data {
            // Encoding strings can't fail, and a one-byte version number is always in range.
            let payload = (try? JSONEncoder().encode(self)) ?? Data()
            return (try? Self.format.encode(payload, version: .first)) ?? Data()
        }
    }
}

/// The versions of the format a registration saves its tokens in.
private enum SavedTokensVersion: UInt8 {
    /// JSON.
    case first = 1
}
