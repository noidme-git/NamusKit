import Foundation
import NamusKitCore

/// VoIP pushes through PushKit, delivered on the main queue.
///
/// The app needs the Voice over IP background mode and the push notification entitlement. Every push it delivers
/// reports a call to CallKit before the delegate returns, through the ``VoIPPushReceiver``, as iOS requires.
///
/// The source keeps its receiver while pushes are on, as a push with no receiver would report no call, and lets it go
/// once they're stopped and PushKit has said the token stopped working, so a call stack the app builds again isn't
/// kept alive. PushKit runs only on iOS, where `init(log:)` makes the source; the rules it keeps don't depend on it,
/// so they're tested anywhere.
@MainActor
public final class PushKitSource: NSObject, VoIPPushSource {
    /// Makes the system's registry, the first time pushes start.
    private let makeRegistry: @MainActor (PushKitSource) -> any VoIPPushRegistry
    private var registry: (any VoIPPushRegistry)?
    /// The receiver pushes and tokens go to, while pushes are on and until PushKit has heard they're off.
    private(set) var receiver: VoIPPushReceiver?
    /// Whether pushes were stopped, so the receiver is let go once PushKit invalidates the token.
    private var isStopping = false
    private let log: Log

    /// Creates a source over the registry `makeRegistry` makes when pushes first start: PushKit's on a device, a fake
    /// in tests. It asks the system for nothing until ``start(_:)``.
    ///
    /// - Parameters:
    ///   - log: Where it writes what the registry hands it, under "calls.pushkit", never with a token or a payload.
    ///   - makeRegistry: Makes the system's registry, handing what it hears to the source it's given.
    init(log: Log, makeRegistry: @escaping @MainActor (PushKitSource) -> any VoIPPushRegistry) {
        self.makeRegistry = makeRegistry
        var log = log
        log.category = "calls.pushkit"
        self.log = log
        super.init()
    }

    /// Asks PushKit for VoIP pushes, and hands `receiver` the token it has already, if any.
    public func start(_ receiver: VoIPPushReceiver) {
        self.receiver = receiver
        isStopping = false
        let registry = registry ?? makeRegistry(self)
        registry.wantsPushes = true
        self.registry = registry
        let token = registry.pushToken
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
        let hasToken = registry.pushToken != nil
        registry.wantsPushes = false
        log.info("Stopped asking PushKit for VoIP pushes, with a token to invalidate: \(hasToken)")
        if hasToken {
            isStopping = true
        } else {
            receiver = nil
        }
    }

    // MARK: What PushKit hands the source

    /// PushKit gave the device's VoIP push token, new or again.
    func tokenDidChange(_ token: Data) {
        log.debug("PushKit gave the VoIP push token")
        receiver?.pushTokenDidChange(token)
    }

    /// The device's VoIP push token stopped working. After ``stop()``, the receiver is let go once it has heard.
    func tokenDidInvalidate() {
        log.notice("PushKit invalidated the VoIP push token")
        receiver?.pushTokenDidChange(nil)
        if isStopping {
            log.debug("Let the receiver go, as pushes were stopped")
            receiver = nil
            isStopping = false
        }
    }

    /// A VoIP push, its payload as JSON, or nil when it can't be: it goes to the receiver, which reports a call
    /// before this returns, and `completion` runs once the system has it. A payload that isn't JSON reaches the
    /// receiver empty, which reports it as a call that ends at once.
    func pushDidArrive(_ json: Data?, completion: @escaping @MainActor () -> Void) {
        if json == nil {
            log.warning("A VoIP push's payload isn't JSON: handed on empty")
        }
        guard let receiver else {
            log.error("A VoIP push arrived with no receiver: no call reported")
            completion()
            return
        }
        receiver.didReceivePush(json ?? Data(), completion: completion)
    }
}
