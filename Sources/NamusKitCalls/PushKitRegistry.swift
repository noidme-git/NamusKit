#if os(iOS)
import Foundation
@preconcurrency import PushKit

/// VoIP pushes through PushKit, delivered on the main queue.
///
/// The app needs the Voice over IP background mode and the push notification entitlement. Every push it delivers
/// reports a call to CallKit before the delegate returns, through the ``VoIPPushReceiver``, as iOS requires.
@MainActor
public final class PushKitRegistry: NSObject, VoIPPushRegistry {
    private var registry: PKPushRegistry?
    /// Kept while registered: a push that comes with no receiver would report no call.
    private var receiver: VoIPPushReceiver?

    /// Creates a registry. It asks PushKit for nothing until ``register(_:)``.
    public override init() {
        super.init()
    }

    /// Asks PushKit for VoIP pushes, and hands `receiver` the token it has already, if any.
    public func register(_ receiver: VoIPPushReceiver) {
        self.receiver = receiver
        let registry = registry ?? PKPushRegistry(queue: .main)
        registry.delegate = self
        registry.desiredPushTypes = [.voIP]
        self.registry = registry
        if let token = registry.pushToken(for: .voIP) {
            receiver.pushTokenDidChange(token)
        }
    }

    /// Stops VoIP pushes; PushKit then invalidates the token.
    public func unregister() {
        registry?.desiredPushTypes = []
    }
}

extension PushKitRegistry: PKPushRegistryDelegate {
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

    /// The device's VoIP push token stopped working.
    public nonisolated func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
        MainActor.assumeIsolated {
            receiver?.pushTokenDidChange(nil)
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
