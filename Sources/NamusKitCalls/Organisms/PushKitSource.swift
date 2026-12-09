#if os(iOS)
import Foundation
import NamusKitCore
@preconcurrency import PushKit

/// VoIP pushes through PushKit, delivered on the main queue.
///
/// The app needs the Voice over IP background mode and the push notification entitlement. Every push it delivers
/// reports a call to CallKit before the delegate returns, through the ``VoIPPushReceiver``, as iOS requires.
///
/// The source keeps its receiver while pushes are on, as a push with no receiver would report no call, and lets it go
/// once they're stopped and PushKit has said the token stopped working, so a call stack the app builds again isn't
/// kept alive.
@MainActor
public final class PushKitSource: NSObject, VoIPPushSource {
    private var registry: PKPushRegistry?
    private var receiver: VoIPPushReceiver?
    /// Whether pushes were stopped, so the receiver is let go once PushKit invalidates the token.
    private var isStopping = false
    private let log: Log

    /// Creates a source. It asks PushKit for nothing until ``start(_:)``.
    ///
    /// - Parameter log: Where it writes what PushKit hands it, under "calls.pushkit", never with a token or a
    ///   payload.
    public init(log: Log = .disabled) {
        var log = log
        log.category = "calls.pushkit"
        self.log = log
        super.init()
    }

    /// Asks PushKit for VoIP pushes, and hands `receiver` the token it has already, if any.
    public func start(_ receiver: VoIPPushReceiver) {
        self.receiver = receiver
        isStopping = false
        let registry = registry ?? PKPushRegistry(queue: .main)
        registry.delegate = self
        registry.desiredPushTypes = [.voIP]
        self.registry = registry
        let token = registry.pushToken(for: .voIP)
        log.info("Asked PushKit for VoIP pushes, with a token already: \(token != nil)")
        if let token {
            receiver.pushTokenDidChange(token)
        }
    }

    /// Stops VoIP pushes; PushKit then invalidates the token. The receiver is let go once it has heard, or at once
    /// when there's no token to invalidate.
    public func stop() {
        guard let registry else {
            log.debug("VoIP pushes never started: the stop does nothing")
            return
        }
        let hasToken = registry.pushToken(for: .voIP) != nil
        registry.desiredPushTypes = []
        log.info("Stopped asking PushKit for VoIP pushes, with a token to invalidate: \(hasToken)")
        if hasToken {
            isStopping = true
        } else {
            receiver = nil
        }
    }
}

extension PushKitSource: PKPushRegistryDelegate {
    /// PushKit gave the device's VoIP push token, new or again.
    public nonisolated func pushRegistry(
        _ registry: PKPushRegistry,
        didUpdate pushCredentials: PKPushCredentials,
        for type: PKPushType
    ) {
        let token = pushCredentials.token
        MainActor.assumeIsolated {
            log.debug("PushKit gave the VoIP push token")
            receiver?.pushTokenDidChange(token)
        }
    }

    /// The device's VoIP push token stopped working. After ``stop()``, the receiver is let go once it has heard.
    public nonisolated func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
        MainActor.assumeIsolated {
            log.notice("PushKit invalidated the VoIP push token")
            receiver?.pushTokenDidChange(nil)
            if isStopping {
                log.debug("Let the receiver go, as pushes were stopped")
                receiver = nil
                isStopping = false
            }
        }
    }

    /// A VoIP push: its payload goes to the receiver as JSON, and it reports a call before this returns.
    public nonisolated func pushRegistry(
        _ registry: PKPushRegistry,
        didReceiveIncomingPushWith payload: PKPushPayload,
        for type: PKPushType,
        completion: @escaping () -> Void
    ) {
        // A payload that isn't JSON reaches the receiver empty, which reports it as a call that ends at once.
        let json = try? JSONSerialization.data(withJSONObject: payload.dictionaryPayload)
        nonisolated(unsafe) let completion = completion
        MainActor.assumeIsolated {
            if json == nil {
                log.warning("A VoIP push's payload isn't JSON: handed on empty")
            }
            guard let receiver else {
                log.error("A VoIP push arrived with no receiver: no call reported")
                completion()
                return
            }
            receiver.didReceivePush(json ?? Data()) { completion() }
        }
    }
}
#endif
