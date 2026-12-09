import Foundation
import NamusKitCore
import NamusKitNotifications

/// Where VoIP pushes come from: PushKit on iOS (``PushKitSource``), or a fake in tests.
///
/// A source delivers on the main actor. It hands the receiver this device's VoIP push token as it learns it, and
/// every VoIP push as it arrives.
@MainActor
public protocol VoIPPushSource: AnyObject, Sendable {
    /// Starts VoIP pushes, handing tokens and pushes to `receiver` from now on, the token already known included.
    func start(_ receiver: VoIPPushReceiver)

    /// Stops VoIP pushes. The system then invalidates the device's token.
    func stop()
}

/// What a VoIP push asks for, as the app's decoder reads it.
public enum VoIPPush: Sendable, Hashable {
    /// Ring a call that came in.
    case ring(IncomingCall)
    /// End a call that rang here, for `reason`: such as ``CallEndReason/remoteHungUp`` when the caller hung up
    /// before it was answered, or ``CallEndReason/answeredElsewhere`` when the person answered on another device.
    case end(UUID, reason: CallEndReason)
}

/// Takes VoIP pushes: rings or ends the call each one is about, and hands this device's VoIP push token to a
/// ``PushRegistration``, which keeps the app's server up to date with it.
///
/// iOS requires every VoIP push to report a call to the system's call screen before the app has finished with it,
/// and stops waking an app that doesn't. The receiver keeps that rule for every push:
///
/// - A push the app's decoder reads as ``VoIPPush/ring(_:)`` rings, through the ``CallCenter``.
/// - A push the decoder reads as ``VoIPPush/end(_:reason:)`` reports its call again, which the system takes as shown
///   already, and ends it.
/// - A copy of a push for a call that's ringing, or one that comes during another call when the center's policy
///   doesn't allow a second, is reported too, and the system or the center deals with it.
/// - A push the decoder can't read, or one about a call that isn't here, is reported as a call that ends at once.
///
/// ```swift
/// let registration = PushRegistration(store: UserDefaultsKeyValueStore(), key: "voip-push-token") { token in
///     try await api.send(.saveVoIPToken(token))
/// }
/// let receiver = VoIPPushReceiver(
///     center: center,
///     source: PushKitSource(),
///     registration: registration,
///     decodePush: { payload in try CallPushPayload.decode(payload).push }
/// )
/// receiver.start() // At launch, every launch: a push that launched the app waits for it.
/// ```
///
/// Give the VoIP token a registration of its own, apart from the one for alert pushes, under a key of its own: the
/// two tokens differ.
@MainActor
public final class VoIPPushReceiver {
    private let center: CallCenter
    private let source: any VoIPPushSource
    private let registration: PushRegistration
    private let decodePush: @Sendable (Data) throws -> VoIPPush
    private let log: Log
    /// The last token handed to the registration, which the next waits for, so tokens reach it in order.
    private var tokenUpdate: Task<Void, Never>?

    /// Creates a receiver. It takes nothing until ``start()``.
    ///
    /// - Parameters:
    ///   - center: Where the calls the pushes bring ring.
    ///   - source: Where the pushes come from: ``PushKitSource`` on iOS.
    ///   - registration: Uploads this device's VoIP push token to the app's server when it changes.
    ///   - decodePush: Reads what a push's JSON payload asks for, opening and checking it as the app's pushes need,
    ///     or throws for a payload that asks for nothing. It runs on the main actor while iOS waits for the call, so
    ///     keep it quick, and never wait on the network in it.
    ///   - log: Where the receiver writes what pushes do, under "calls.voip-push", with call identifiers redacted and
    ///     never a token.
    public init(
        center: CallCenter,
        source: any VoIPPushSource,
        registration: PushRegistration,
        decodePush: @escaping @Sendable (Data) throws -> VoIPPush,
        log: Log = .disabled
    ) {
        self.center = center
        self.source = source
        self.registration = registration
        self.decodePush = decodePush
        var log = log
        log.category = "calls.voip-push"
        self.log = log
    }

    /// Starts VoIP pushes. Call it early at every launch: a push that launched the app is delivered once the app
    /// starts them.
    public func start() {
        log.info("Started VoIP pushes")
        source.start(self)
    }

    /// Stops VoIP pushes.
    public func stop() {
        log.info("Stopped VoIP pushes")
        source.stop()
    }

    // MARK: Pushes

    /// Rings or ends the call a VoIP push is about, reporting a call to the system before this returns whatever the
    /// push holds, and calls `completion` once the system has it.
    ///
    /// - Parameters:
    ///   - payload: The push's payload, as JSON.
    ///   - completion: Called on the main actor once the system has the call; the source tells iOS the push is
    ///     handled then.
    public func didReceivePush(_ payload: Data, completion: @escaping @MainActor () -> Void) {
        log.debug("A VoIP push arrived: \(payload.count) bytes")
        let push: VoIPPush
        do {
            push = try decodePush(payload)
        } catch {
            log.warning("A VoIP push asked for nothing, reported and ended: \(error)")
            center.system.reportDiscardedCall(completion: completion)
            return
        }
        switch push {
        case .ring(let incoming):
            log.info("A VoIP push rings call \(redacted: incoming.id)")
            center.receivePushedCall(incoming, completion: completion)
        case .end(let id, let reason):
            log.info("A VoIP push ends call \(redacted: id): \(public: reason.logName)")
            center.receivePushedEnd(of: id, reason: reason, completion: completion)
        }
    }

    // MARK: Tokens

    /// The device's VoIP push token changed, or stopped working when nil.
    ///
    /// A new token goes to the ``PushRegistration``, which uploads it unless the server has it already. A token that
    /// stopped working is left as the registration has it: the system hands a new one in once pushes start again,
    /// and that one replaces it.
    public func pushTokenDidChange(_ token: Data?) {
        guard let token else {
            log.notice("The VoIP push token stopped working")
            return
        }
        log.debug("A VoIP push token arrived: handing it to the registration")
        let registration = registration
        let previous = tokenUpdate
        tokenUpdate = Task {
            await previous?.value
            // The registration logs a failed upload, and tries again with the next token or `uploadIfNeeded()`.
            try? await registration.update(deviceToken: token)
        }
    }

    /// Waits until the tokens handed in so far have reached the registration, for tests.
    func waitForTokenUpdates() async {
        await tokenUpdate?.value
    }
}
