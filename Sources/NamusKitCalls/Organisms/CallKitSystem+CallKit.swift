#if os(iOS)
@preconcurrency import CallKit
import Foundation
import NamusKitCore

// CallKit as the system's call service: its provider, call controller and call observer, behind CallScreenService.
extension CallKitSystem {
    /// Creates the system's call screen.
    ///
    /// - Parameters:
    ///   - configuration: What calls can do and how they show: video, how many at once (one call group without call
    ///     waiting, two with), handle types, ringtone, icon, and whether the system's recent calls keep them.
    ///   - placeholderCallerName: The name shown for the moment a call that ends at once is up, for a VoIP push
    ///     with no call to ring; nil shows no name.
    ///   - clock: The clock that times a held Accept's limit and a held call's resume.
    ///   - now: The date a call's timer starts at when its Accept is let go before it connects.
    ///   - log: Where it writes what it tells and asks CallKit and what CallKit does, under "calls.callkit", with call
    ///     identifiers redacted and never a handle or a name.
    public convenience init(
        configuration: CXProviderConfiguration,
        placeholderCallerName: String? = nil,
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        let service = CallKitService(configuration: configuration)
        self.init(service: service, placeholderCallerName: placeholderCallerName, clock: clock, now: now, log: log)
        service.provider.setDelegate(self, queue: nil)
        service.controller.callObserver.setDelegate(self, queue: nil)
    }
}

/// CallKit's provider, call controller and call observer, as ``CallKitSystem`` uses them.
@MainActor
final class CallKitService: CallScreenService {
    let provider: CXProvider
    let controller = CXCallController()

    init(configuration: CXProviderConfiguration) {
        provider = CXProvider(configuration: configuration)
    }

    var incomingCallErrorDomain: String {
        CXErrorDomainIncomingCall
    }

    var requestErrorDomain: String {
        CXErrorDomainRequestTransaction
    }

    var includesCallsInRecents: Bool {
        get { provider.configuration.includesCallsInRecents }
        set {
            let configuration = provider.configuration.copy() as? CXProviderConfiguration ?? provider.configuration
            configuration.includesCallsInRecents = newValue
            provider.configuration = configuration
        }
    }

    var observedCalls: [HeldCallRecovery.ObservedCall] {
        controller.callObserver.calls.map {
            HeldCallRecovery.ObservedCall(id: $0.uuid, hasEnded: $0.hasEnded, isOnHold: $0.isOnHold)
        }
    }

    func reportIncomingCall(
        _ id: UUID,
        from handle: CallHandle,
        showing screen: CallScreen,
        completion: @escaping @MainActor @Sendable (NSError?) -> Void
    ) {
        let update = Self.update(for: screen)
        update.remoteHandle = Self.handle(for: handle)
        provider.reportNewIncomingCall(with: id, update: update) { error in
            let error = error.map { $0 as NSError }
            Task { @MainActor in completion(error) }
        }
    }

    func reportUpdated(_ id: UUID, showing screen: CallScreen) {
        provider.reportCall(with: id, updated: Self.update(for: screen))
    }

    func reportConnecting(_ id: UUID) {
        provider.reportOutgoingCall(with: id, startedConnectingAt: nil)
    }

    func reportConnected(_ id: UUID, at date: Date) {
        provider.reportOutgoingCall(with: id, connectedAt: date)
    }

    func reportEnded(_ id: UUID, at date: Date?, reason: SystemEndReason) {
        provider.reportCall(with: id, endedAt: date, reason: Self.endedReason(for: reason))
    }

    func request(_ request: CallSystemRequest, completion: @escaping @MainActor @Sendable (NSError?) -> Void) {
        controller.request(CXTransaction(action: Self.action(for: request))) { error in
            let error = error.map { $0 as NSError }
            Task { @MainActor in completion(error) }
        }
    }

    // MARK: Mapping

    static func action(for request: CallSystemRequest) -> CXCallAction {
        switch request {
        case .start(let call):
            let start = CXStartCallAction(call: call.id, handle: handle(for: call.handle))
            start.isVideo = call.hasVideo
            return start
        case .answer(let id):
            return CXAnswerCallAction(call: id)
        case .end(let id):
            return CXEndCallAction(call: id)
        case .setHeld(let id, let isOnHold):
            return CXSetHeldCallAction(call: id, onHold: isOnHold)
        case .setMuted(let id, let isMuted):
            return CXSetMutedCallAction(call: id, muted: isMuted)
        }
    }

    static func handle(for handle: CallHandle) -> CXHandle {
        let type: CXHandle.HandleType = switch handle.kind {
        case .generic: .generic
        case .phoneNumber: .phoneNumber
        case .emailAddress: .emailAddress
        }
        return CXHandle(type: type, value: handle.value)
    }

    /// The update for `screen`: every call can be held, holds one person, and takes no keypad tones.
    static func update(for screen: CallScreen) -> CXCallUpdate {
        let update = CXCallUpdate()
        // The handle stays unset, so the system keeps the one it shows: CallKit applies every property an update
        // assigns, nil included.
        update.localizedCallerName = screen.displayName
        update.hasVideo = screen.hasVideo
        update.supportsHolding = true
        update.supportsGrouping = false
        update.supportsUngrouping = false
        update.supportsDTMF = false
        return update
    }

    static func endedReason(for reason: SystemEndReason) -> CXCallEndedReason {
        switch reason {
        case .remoteEnded: .remoteEnded
        case .unanswered: .unanswered
        case .failed: .failed
        case .answeredElsewhere: .answeredElsewhere
        case .declinedElsewhere: .declinedElsewhere
        }
    }
}

extension CXAction: CallScreenAction {}

extension CXAnswerCallAction: CallScreenAnswer {
    func fulfill(connectedAt date: Date) {
        fulfill(withDateConnected: date)
    }
}
#endif
