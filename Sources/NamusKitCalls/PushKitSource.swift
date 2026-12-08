#if os(iOS)
import Foundation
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

    /// Creates a source. It asks PushKit for nothing until ``start(_:)``.
    public override init() {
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
        if let token = registry.pushToken(for: .voIP) {
            receiver.pushTokenDidChange(token)
        }
    }

    /// Stops VoIP pushes; PushKit then invalidates the token. The receiver is let go once it has heard, or at once
    /// when there's no token to invalidate.
    public func stop() {
        guard let registry else { return }
        let hasToken = registry.pushToken(for: .voIP) != nil
        registry.desiredPushTypes = []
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
            receiver?.pushTokenDidChange(token)
        }
    }

    /// The device's VoIP push token stopped working. After ``stop()``, the receiver is let go once it has heard.
    public nonisolated func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
        MainActor.assumeIsolated {
            receiver?.pushTokenDidChange(nil)
            if isStopping {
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
        let json = (try? JSONSerialization.data(withJSONObject: payload.dictionaryPayload)) ?? Data()
        nonisolated(unsafe) let completion = completion
        MainActor.assumeIsolated {
            guard let receiver else {
                completion()
                return
            }
            receiver.didReceivePush(json) { completion() }
        }
    }
}
#endif
