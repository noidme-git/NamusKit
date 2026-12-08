import CryptoKit
import Foundation
import NamusKitCore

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
public actor PushRegistration {
    /// The latest device token handed in, as lowercase hex; nil until one is.
    public private(set) var deviceToken: String?

    private let upload: @Sendable (String) async throws -> Void
    private let store: any KeyValueStore
    private let key: String
    private let log: Log?
    /// The upload under way, which other calls join or wait for.
    private var uploading: (token: String, task: Task<Void, any Error>)?
    /// Counts wipes and forgets, so an upload that finishes after one doesn't note its token as uploaded.
    private var resets = 0

    /// Creates a registration.
    ///
    /// - Parameters:
    ///   - store: Where the registration saves a hash of the token it last uploaded.
    ///   - key: The key the hash is saved under.
    ///   - log: Where the registration notes uploads and failures, with tokens redacted.
    ///   - upload: Sends the device token, as lowercase hex, to your server. Throw when it didn't get there, so it's
    ///     sent again later.
    public init(
        store: any KeyValueStore,
        key: String = "notifications.device-token",
        log: Log? = nil,
        upload: @escaping @Sendable (_ deviceToken: String) async throws -> Void
    ) {
        self.store = store
        self.key = key
        self.log = log
        self.upload = upload
    }

    /// Takes the device token the system handed the app, and uploads it unless it's the token last uploaded.
    ///
    /// Call it from the app delegate's `application(_:didRegisterForRemoteNotificationsWithDeviceToken:)`. An empty
    /// token is ignored.
    ///
    /// - Throws: What the uploader threw, when the upload failed.
    public func update(deviceToken token: Data) async throws {
        guard !token.isEmpty else {
            log?.warning("Ignored an empty device token")
            return
        }
        let hex = Self.hex(token)
        if hex != deviceToken {
            deviceToken = hex
            log?.debug("Got the device token \(redacted: hex)")
        }
        try await uploadIfNeeded()
    }

    /// Uploads the latest device token if it isn't the one last uploaded, such as after an upload failed.
    ///
    /// When an upload of the same token is under way, this waits for it instead of uploading again. When the token
    /// changed during an upload, the newer one is uploaded after it.
    ///
    /// - Throws: What the uploader threw, when the upload failed.
    public func uploadIfNeeded() async throws {
        while let token = deviceToken, !isUploaded(token) {
            if let uploading {
                if uploading.token == token {
                    try await uploading.task.value
                } else {
                    // An older token is still on its way: let it finish, then send the newer one.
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
        store.remove(key)
    }

    /// Adds the registration's step to a data wipe: it forgets the device token and which one was uploaded, so nothing
    /// is uploaded until the system hands the token in again.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("push-registration") { [self] in
            await removeAll()
        })
    }

    // MARK: Uploading

    /// Uploads `token`, and notes it as uploaded once it got there.
    private func send(_ token: String) async throws {
        let resetsBefore = resets
        do {
            try await upload(token)
        } catch {
            uploading = nil
            log?.warning("Couldn't upload the device token \(redacted: token): \(error)")
            throw error
        }
        uploading = nil
        guard resets == resetsBefore else { return }
        store.save(Self.digest(of: token), to: key)
        log?.info("Uploaded the device token \(redacted: token)")
    }

    private func isUploaded(_ token: String) -> Bool {
        store.load(key) == Self.digest(of: token)
    }

    private func removeAll() {
        resets += 1
        deviceToken = nil
        store.remove(key)
    }

    /// What the registration saves in place of a token: its SHA-256 hash.
    static func digest(of token: String) -> Data {
        Data(SHA256.hash(data: Data(token.utf8)))
    }

    /// `bytes` as lowercase hex, two digits a byte.
    static func hex(_ bytes: Data) -> String {
        let digits = Array("0123456789abcdef")
        var text = ""
        text.reserveCapacity(bytes.count * 2)
        for byte in bytes {
            text.append(digits[Int(byte >> 4)])
            text.append(digits[Int(byte & 0x0F)])
        }
        return text
    }
}
