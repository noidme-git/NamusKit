import CryptoKit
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
/// such as once the network is back. The registration saves a hash of the token it last uploaded, never the token,
/// and logs tokens only redacted.
///
/// The saved hash tells a launch whether an earlier one uploaded the first token handed in. After that, the
/// registration goes by what it uploaded itself, so a store that doesn't keep what's saved, such as one protected
/// while the device is locked, costs at most one upload of a token per launch.
public actor PushRegistration {
    /// The latest device token handed in, as lowercase hex; nil until one is.
    public private(set) var deviceToken: String?

    private let upload: @Sendable (String) async throws -> Void
    private let unregister: (@Sendable (String) async throws -> Void)?
    private let store: any KeyValueStore
    private let key: String
    private let log: Log
    /// The upload under way, which other calls join or wait for.
    private var uploading: (token: String, task: Task<Void, any Error>)?
    /// Which token the server has, as far as this launch knows.
    private var uploaded = UploadedToken.unknown
    /// Counts wipes and forgets, so an upload that finishes after one doesn't note its token as uploaded.
    private var resets = 0
    /// Whether the wipe step is under way: no upload starts meanwhile.
    private var isRemoving = false
    /// How many times a call has waited for an upload under way, and the tests waiting for that count.
    private var joins = 0
    private var joinWatchers: [(count: Int, continuation: CheckedContinuation<Void, Never>)] = []

    /// Which token the server has, as far as a launch knows.
    private enum UploadedToken: Equatable {
        /// Not asked yet: the saved hash says whether an earlier launch uploaded the first token handed in.
        case unknown
        /// This token, as uploaded in this launch or an earlier one; nil for none the registration can name.
        case known(String?)
    }

    /// Creates a registration.
    ///
    /// - Parameters:
    ///   - store: Where the registration saves a hash of the token it last uploaded.
    ///   - key: The key the hash is saved under.
    ///   - log: Where the registration notes what it does, under the "notifications.push-registration" category:
    ///     tokens received, uploads skipped, joined, made and failed, and tokens forgotten. Tokens are redacted.
    ///   - upload: Sends the device token, as lowercase hex, to your server. Throw when it didn't get there, so it's
    ///     sent again later.
    ///   - unregister: Asks your server to forget a device token, so it stops sending pushes to it, when the app's
    ///     data is wiped; nil when the server has no such call, in which case the app should unregister for remote
    ///     notifications itself. Throw when it didn't get there, so the wipe stays pending.
    public init(
        store: any KeyValueStore,
        key: String = "notifications.device-token",
        log: Log = .disabled,
        upload: @escaping @Sendable (_ deviceToken: String) async throws -> Void,
        unregister: (@Sendable (_ deviceToken: String) async throws -> Void)? = nil
    ) {
        var log = log
        log.category = "notifications.push-registration"
        self.store = store
        self.key = key
        self.log = log
        self.upload = upload
        self.unregister = unregister
    }

    /// Takes the device token the system handed the app, and uploads it unless it's the token last uploaded.
    ///
    /// Call it from the app delegate's `application(_:didRegisterForRemoteNotificationsWithDeviceToken:)`. An empty
    /// token is ignored.
    ///
    /// - Throws: What the uploader threw, when the upload failed.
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

    /// Uploads the latest device token if it isn't the one last uploaded, such as after an upload failed.
    ///
    /// When an upload of the same token is under way, this waits for it instead of uploading again. When the token
    /// changed during an upload, the newer one is uploaded after it.
    ///
    /// While the registration's data-wipe step runs, this does nothing.
    ///
    /// - Throws: What the uploader threw, when the upload failed, and `CancellationError` when the calling task is
    ///   cancelled before an upload starts.
    public func uploadIfNeeded() async throws {
        while let token = tokenToUpload() {
            try Task.checkCancellation()
            if let uploading {
                noteJoin()
                if uploading.token == token {
                    log.debug("Joined the upload of \(redacted: token) under way")
                    try await uploading.task.value
                } else {
                    // An older token is still on its way: let it finish, then send the newer one.
                    log.debug("Waiting for the upload of an older token before sending \(redacted: token)")
                    _ = try? await uploading.task.value
                }
                continue
            }
            let task = Task { try await self.send(token) }
            uploading = (token, task)
            try await task.value
        }
    }

    /// Forgets which token was uploaded, so the next one handed in, or ``uploadIfNeeded()``, uploads it again: for
    /// when the server has lost it, or the person signed in to another account.
    public func forgetUploadedToken() {
        resets += 1
        uploaded = .known(nil)
        store.remove(key)
        log.info("Forgot which device token was uploaded: the next check uploads it again")
    }

    /// Adds the registration's step to a data wipe, with the copies kept on servers.
    ///
    /// The step stops the upload under way and waits for it, then asks the server to forget the tokens the
    /// registration knows of, through `unregister`, and forgets them itself, so nothing is uploaded until the system
    /// hands the token in again. When the server can't be reached, it throws, so the wipe stays pending.
    ///
    /// - Parameters:
    ///   - registry: The registry to add the step to.
    ///   - timeLimit: How long the step may wait for the server, or nil for the wipe's limit for every step.
    public nonisolated func register(into registry: inout Registry, timeLimit: Duration? = nil) {
        registry.add(DataWipe.Step("push-registration", timeLimit: timeLimit) { [self] in
            try await removeAll()
        })
    }

    // MARK: Uploading

    /// Uploads `token`, and notes it as uploaded once it got there.
    private func send(_ token: String) async throws {
        let resetsBefore = resets
        log.info("Uploading the device token \(redacted: token)")
        do {
            try await upload(token)
        } catch {
            uploading = nil
            log.error("Couldn't upload the device token \(redacted: token): \(error)")
            throw error
        }
        uploading = nil
        guard resets == resetsBefore else {
            log.debug("Uploaded \(redacted: token), but it was forgotten meanwhile: not counting it as uploaded")
            return
        }
        uploaded = .known(token)
        store.save(Self.digest(of: token), to: key)
        log.info("Uploaded the device token \(redacted: token)")
    }

    /// Whether the server has `token`. Only for the first token handed in is the saved hash asked, since a store that
    /// doesn't keep what's saved would otherwise hide every upload.
    /// The token to upload now, or nil when there's none to upload, saying why.
    private func tokenToUpload() -> String? {
        guard !isRemoving else {
            log.debug("Not uploading: the device token is being forgotten")
            return nil
        }
        guard let token = deviceToken else {
            log.debug("Not uploading: there's no device token yet")
            return nil
        }
        guard !isUploaded(token) else {
            log.debug("The device token \(redacted: token) is up to date on the server")
            return nil
        }
        return token
    }

    private func isUploaded(_ token: String) -> Bool {
        if uploaded == .unknown {
            let isSaved = store.load(key) == Self.digest(of: token)
            uploaded = .known(isSaved ? token : nil)
            log.debug("Read whether \(redacted: token) was uploaded before: \(isSaved)")
        }
        return uploaded == .known(token)
    }

    /// Stops the upload under way, asks the server to forget the tokens this registration knows of, then forgets
    /// them. Throws, leaving them known, when the server couldn't be asked.
    private func removeAll() async throws {
        isRemoving = true
        defer { isRemoving = false }
        resets += 1
        if let uploading {
            noteJoin()
            log.debug("Cancelling the upload under way before forgetting the device token")
            uploading.task.cancel()
            // Waited for, so an upload can't reach the server after it was asked to forget the token.
            _ = try? await uploading.task.value
        }
        if let unregister {
            var tokens: [String] = []
            if case .known(let token?) = uploaded { tokens.append(token) }
            if let deviceToken, !tokens.contains(deviceToken) { tokens.append(deviceToken) }
            for token in tokens {
                do {
                    try await unregister(token)
                } catch {
                    log.error("Couldn't ask the server to forget the device token \(redacted: token): \(error)")
                    throw error
                }
                log.info("Asked the server to forget the device token \(redacted: token)")
            }
        }
        deviceToken = nil
        uploaded = .known(nil)
        store.remove(key)
        log.info("Forgot the device token")
    }

    /// What the registration saves in place of a token: its SHA-256 hash.
    static func digest(of token: String) -> Data {
        Data(SHA256.hash(data: Data(token.utf8)))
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
