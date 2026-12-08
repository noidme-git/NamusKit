import Foundation
import NamusKitCore

/// Where VoIP pushes come from: PushKit on iOS (``PushKitRegistry``), or a fake in tests.
///
/// A registry delivers on the main actor. It hands the receiver this device's VoIP push token as it learns it,
/// and every VoIP push as it arrives.
@MainActor
public protocol VoIPPushRegistry: AnyObject, Sendable {
    /// Registers for VoIP pushes, handing tokens and pushes to `receiver` from now on, the token already known
    /// included.
    func register(_ receiver: VoIPPushReceiver)

    /// Stops VoIP pushes. The system then invalidates the device's token, which the receiver withdraws from the
    /// app's server.
    func unregister()
}

/// Sends this device's VoIP push token to the app's server, which pushes calls to it.
///
/// ```swift
/// struct ServerTokenUploader: PushTokenUploader {
///     let api: APIClient
///
///     func upload(_ token: Data) async throws {
///         try await api.send(.saveVoIPToken(token))
///     }
///     func removeToken() async throws {
///         try await api.send(.removeVoIPToken)
///     }
/// }
/// ```
public protocol PushTokenUploader: Sendable {
    /// Sends the token, replacing the one the server had.
    ///
    /// - Throws: When the server didn't take it; the receiver sends it again on the next
    ///   ``VoIPPushReceiver/uploadTokenIfNeeded()``.
    func upload(_ token: Data) async throws

    /// Tells the server to forget the token: it stopped working.
    ///
    /// - Throws: When the server didn't take it; the receiver tries again on the next
    ///   ``VoIPPushReceiver/uploadTokenIfNeeded()``.
    func removeToken() async throws
}

/// Takes VoIP pushes: rings the call each one brings, and keeps the app's server up to date with this device's
/// push token.
///
/// iOS requires every VoIP push to report a call to the system's call screen before the app has finished with it,
/// and stops waking an app that doesn't. The receiver keeps that rule for every push:
///
/// - A push the app's decoder turns into an ``IncomingCall`` rings, through the ``CallCenter``.
/// - A copy of a push for a call that's ringing, or one that comes during another call when the center's policy
///   doesn't allow a second, is reported too, and the system or the center deals with it.
/// - A push the decoder can't read, or one for a call that ended, is reported as a call that ends at once.
///
/// ```swift
/// let receiver = VoIPPushReceiver(
///     center: center,
///     registry: PushKitRegistry(),
///     uploader: ServerTokenUploader(api: api),
///     store: UserDefaultsKeyValueStore(defaults: .standard),
///     decodeCall: { payload in try RingPayload.decode(payload).incomingCall }
/// )
/// receiver.start() // At launch, every launch: a push that launched the app waits for it.
/// ```
@MainActor
public final class VoIPPushReceiver {
    private let center: CallCenter
    private let registry: any VoIPPushRegistry
    private let uploader: any PushTokenUploader
    private let store: any KeyValueStore
    private let decodeCall: @Sendable (Data) throws -> IncomingCall
    private let log: Log

    /// What the registry has said this launch about the token.
    private var token = TokenState.unknown
    /// The upload under way, if any.
    private var upload: Task<Void, Never>?

    /// The key the token last sent to the server is saved under.
    static let uploadedTokenKey = "calls.voipPushToken.uploaded"

    private enum TokenState: Equatable {
        /// Nothing yet: the server keeps what it was last sent.
        case unknown
        case known(Data)
        /// It stopped working.
        case invalidated
    }

    /// Creates a receiver. It takes nothing until ``start()``.
    ///
    /// - Parameters:
    ///   - center: Where the calls the pushes bring ring.
    ///   - registry: Where the pushes come from: ``PushKitRegistry`` on iOS.
    ///   - uploader: Sends the token to the app's server.
    ///   - store: Where the token last sent is saved, so a relaunch doesn't send it again. The default, in memory,
    ///     sends it once a launch.
    ///   - decodeCall: Reads the call a push's JSON payload carries, opening and checking it as the app's pushes
    ///     need, or throws for a payload that brings no call to ring. It runs on the main actor while iOS waits for
    ///     the call, so keep it quick, and never wait on the network in it.
    ///   - log: Where the receiver writes what pushes do, under its own category.
    public init(
        center: CallCenter,
        registry: any VoIPPushRegistry,
        uploader: any PushTokenUploader,
        store: any KeyValueStore = InMemoryKeyValueStore(),
        decodeCall: @escaping @Sendable (Data) throws -> IncomingCall,
        log: Log = .disabled
    ) {
        self.center = center
        self.registry = registry
        self.uploader = uploader
        self.store = store
        self.decodeCall = decodeCall
        var log = log
        log.category = "voip"
        self.log = log
    }

    /// Registers for VoIP pushes. Call it early at every launch: a push that launched the app is delivered once
    /// the app registers.
    public func start() {
        registry.register(self)
    }

    /// Stops VoIP pushes. The token is withdrawn from the server once the system invalidates it.
    public func stop() {
        registry.unregister()
    }

    // MARK: Pushes

    /// Rings the call a VoIP push brings, reporting a call to the system before this returns whatever the push
    /// holds, and calls `completion` once the system has it.
    ///
    /// - Parameters:
    ///   - payload: The push's payload, as JSON.
    ///   - completion: Called on the main actor once the system has the call; the registry tells iOS the push is
    ///     handled then.
    public func didReceivePush(_ payload: Data, completion: @escaping @MainActor () -> Void) {
        let incoming: IncomingCall
        do {
            incoming = try decodeCall(payload)
        } catch {
            log.warning("A VoIP push brought no call, reported and ended: \(error)")
            center.system.reportDiscardedCall(completion: completion)
            return
        }
        log.info("A VoIP push rings call \(redacted: incoming.id)")
        center.receivePushedCall(incoming, completion: completion)
    }

    // MARK: Tokens

    /// The device's VoIP push token changed, or stopped working when nil; the server gets the change.
    public func pushTokenDidChange(_ token: Data?) {
        self.token = token.map(TokenState.known) ?? .invalidated
        log.info("The VoIP push token \(public: token == nil ? "stopped working" : "is known")")
        Task { await uploadTokenIfNeeded() }
    }

    /// Sends the server the token, or withdraws one that stopped working, unless it has it already.
    ///
    /// The receiver does this as the token changes; call it again after a failure, such as when the network comes
    /// back or the app becomes active. While an upload is under way, this waits for it instead: it sends whatever
    /// changed meanwhile too.
    public func uploadTokenIfNeeded() async {
        if let upload {
            await upload.value
            return
        }
        let task = Task {
            await syncToken()
            // In the same step as the last check, so a change after it starts an upload of its own.
            upload = nil
        }
        upload = task
        await task.value
    }

    /// Sends what the server should have until it has it, or a send fails.
    private func syncToken() async {
        while true {
            let uploaded = store.load(Self.uploadedTokenKey)
            switch token {
            case .unknown:
                return
            case .known(let current):
                guard current != uploaded else { return }
                do {
                    try await uploader.upload(current)
                } catch {
                    log.warning("The VoIP push token wasn't sent: \(error)")
                    return
                }
                store.save(current, to: Self.uploadedTokenKey)
                log.info("The VoIP push token was sent")
            case .invalidated:
                guard uploaded != nil else { return }
                do {
                    try await uploader.removeToken()
                } catch {
                    log.warning("The VoIP push token wasn't withdrawn: \(error)")
                    return
                }
                store.remove(Self.uploadedTokenKey)
                log.info("The VoIP push token was withdrawn")
            }
        }
    }
}
