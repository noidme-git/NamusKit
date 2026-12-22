#if os(iOS)
import Foundation
import NamusKitCore
@preconcurrency import PushKit

// PushKit as the system's VoIP push registry, behind VoIPPushRegistry: the source is its delegate, and hands each
// thing it hears to the rules.
extension PushKitSource {
    /// Creates a source. It asks PushKit for nothing until ``start(_:)``.
    ///
    /// - Parameter log: Where it writes what PushKit hands it, under "calls.pushkit", never with a token or a
    ///   payload.
    public convenience init(log: Log = .disabled) {
        self.init(log: log) { source in PushKitRegistry(delegate: source) }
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
            tokenDidChange(token)
        }
    }

    /// The device's VoIP push token stopped working. After ``stop()``, the receiver is let go once it has heard.
    public nonisolated func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
        MainActor.assumeIsolated {
            tokenDidInvalidate()
        }
    }

    /// A VoIP push: its payload goes to the receiver as JSON, and it reports a call before this returns.
    public nonisolated func pushRegistry(
        _ registry: PKPushRegistry,
        didReceiveIncomingPushWith payload: PKPushPayload,
        for type: PKPushType,
        completion: @escaping () -> Void
    ) {
        let json = PushPayload.encode(payload.dictionaryPayload)
        nonisolated(unsafe) let completion = completion
        MainActor.assumeIsolated {
            pushDidArrive(json) { completion() }
        }
    }
}

/// PushKit's registry for VoIP pushes, delivering on the main queue, as ``PushKitSource`` uses it.
@MainActor
final class PushKitRegistry: VoIPPushRegistry {
    private let registry = PKPushRegistry(queue: .main)

    init(delegate: PushKitSource) {
        registry.delegate = delegate
    }

    var pushToken: Data? {
        registry.pushToken(for: .voIP)
    }

    var wantsPushes: Bool {
        get { registry.desiredPushTypes?.contains(.voIP) == true }
        set { registry.desiredPushTypes = newValue ? [.voIP] : [] }
    }
}
#endif
