import Foundation

/// The system's call service as ``CallKitSystem`` uses it: CallKit's provider, call controller and call observer on
/// an iOS device, and a fake in tests, so the rules CallKitSystem keeps run, and are tested, anywhere.
///
/// Every method is called on the main actor, and calls its completion there.
@MainActor
protocol CallScreenService: AnyObject {
    /// The system's error domain for a call it won't ring.
    var incomingCallErrorDomain: String { get }
    /// The system's error domain for a request it refuses.
    var requestErrorDomain: String { get }
    /// Whether the system's recent calls keep the app's calls. Each change goes to the system's call service.
    var includesCallsInRecents: Bool { get set }
    /// The device's calls, the app's and any other's, as the system's call observer sees them.
    var observedCalls: [HeldCallRecovery.ObservedCall] { get }

    /// Rings call `id` from `handle`, the other side's, showing `screen`, and calls `completion` with the system's
    /// refusal, or nil.
    func reportIncomingCall(
        _ id: UUID,
        from handle: CallHandle,
        showing screen: CallScreen,
        completion: @escaping @MainActor @Sendable (NSError?) -> Void
    )
    /// Shows `screen` for call `id`, which the system has, under the handle it shows.
    func reportUpdated(_ id: UUID, showing screen: CallScreen)
    /// The other side answered this device's call `id`, which is connecting.
    func reportConnecting(_ id: UUID)
    /// This device's call `id` connected at `date`.
    func reportConnected(_ id: UUID, at date: Date)
    /// Call `id` ended at `date`, nil for now, shown in the recent calls as `reason`.
    func reportEnded(_ id: UUID, at date: Date?, reason: SystemEndReason)
    /// Hands `request` to the system as a transaction, and calls `completion` with its refusal, or nil.
    func request(_ request: CallSystemRequest, completion: @escaping @MainActor @Sendable (NSError?) -> Void)
}

/// How a call shows on the system's call screen, under the handle the system has for it: the one it rang with, or
/// the one its start asked for, which its screen and recent calls keep. Every call can be held, holds one person, and
/// takes no keypad tones.
struct CallScreen: Equatable {
    /// The name shown; nil shows the handle.
    var displayName: String?
    /// Whether the call shows as a video call.
    var hasVideo = false
}

/// An action the system performed, waiting for the app to say it's done: CallKit's action on a device.
@MainActor
protocol CallScreenAction: AnyObject {
    /// The action is done.
    func fulfill()
    /// The action failed: the app refused it, or its call ended first.
    func fail()
}

/// The system's Accept of a call that came in, held until the call connects.
@MainActor
protocol CallScreenAnswer: CallScreenAction {
    /// When the system gives up on the Accept, and ends the call.
    var timeoutDate: Date { get }
    /// The Accept is done: the call's timer counts from `date`.
    func fulfill(connectedAt date: Date)
}
