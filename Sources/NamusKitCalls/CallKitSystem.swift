#if os(iOS)
import AVFoundation
@preconcurrency import CallKit
import Foundation
import NamusKitCore

/// The system's call screen through CallKit: ringing on the lock screen, answer and decline, the in-call controls,
/// the audio session, and the system's recent calls.
///
/// ```swift
/// let configuration = CXProviderConfiguration()
/// configuration.supportsVideo = true
/// configuration.maximumCallGroups = 1  // Two with call waiting.
/// configuration.maximumCallsPerCallGroup = 1
/// configuration.supportedHandleTypes = [.generic]
/// let center = CallCenter(system: CallKitSystem(configuration: configuration), media: engine)
/// ```
///
/// Beyond passing reports and requests through, it keeps CallKit's rules:
///
/// - **Answer.** The system's Accept is held until the call connects, so the screen says "Connecting…" and its timer
///   starts as the call is through, the same as on the other side. Shortly before CallKit would give up on it, it's
///   let go, and the call goes on.
/// - **Hold.** Calls can be held, so a phone call during one offers "Hold & Accept". A call the system held for a
///   phone call whose other side hung up first, which the system doesn't give back, is taken off hold once no other
///   call is left on the device.
/// - **Recents.** A call reported only to be ended, for a VoIP push with no call to ring, is kept out of the
///   system's recent calls.
/// - Keypad tones and merging calls are refused at once, rather than left to time out.
///
/// CallKit activates the app's audio session for a call: the media engine starts audio when told to, and never
/// activates the session itself.
@MainActor
public final class CallKitSystem: NSObject, CallSystem {
    /// Where the system hands what it performs; the ``CallCenter`` sets it.
    public var actionHandler: (@MainActor (CallSystemAction) -> Bool)?

    let provider: CXProvider
    let controller = CXCallController()
    /// Whether the app's configuration keeps calls in the system's recent calls.
    let includesCallsInRecents: Bool
    let placeholderCallerName: String?
    let log: Log

    /// The calls this device makes, as the app asked to start them, until they end.
    var outgoingCalls: [UUID: Call] = [:]
    /// Each call's Accept, held until the call connects, with the task that lets it go before CallKit's timeout.
    var heldAnswers: [UUID: (action: CXAnswerCallAction, deadline: Task<Void, Never>)] = [:]
    /// When calls that came in connected, for an Accept that comes after the call connected: answered in the app,
    /// the system's Accept can follow late.
    var connectedDates: [UUID: Date] = [:]
    /// Calls the app asked to hold, so their hold isn't taken for one the system did for another call.
    var requestedHolds: Set<UUID> = []
    /// Calls the system held for another call, until it gives them back.
    var systemHeldCalls: Set<UUID> = []
    /// Calls reported only to be ended: the system's recent calls are off while one is up.
    var discardedCalls: Set<UUID> = []

    /// A held Accept is let go this long before CallKit would end the call for it.
    static let answerTimeoutMargin: Duration = .seconds(5)
    /// After the last other call ends, the system's own "off hold" has this long to come.
    static let resumeDelay: Duration = .milliseconds(500)

    /// Creates the system's call screen.
    ///
    /// - Parameters:
    ///   - configuration: What calls can do and how they show: video, how many at once (one call group without call
    ///     waiting, two with), handle types, ringtone, icon, and whether the system's recent calls keep them.
    ///   - placeholderCallerName: The name shown for the moment a call that ends at once is up, for a VoIP push
    ///     with no call to ring; nil shows no name.
    ///   - log: Where it writes what the system does, under its own category.
    public init(configuration: CXProviderConfiguration, placeholderCallerName: String? = nil, log: Log = .disabled) {
        provider = CXProvider(configuration: configuration)
        includesCallsInRecents = configuration.includesCallsInRecents
        self.placeholderCallerName = placeholderCallerName
        var log = log
        log.category = "callkit"
        self.log = log
        super.init()
        provider.setDelegate(self, queue: nil)
        controller.callObserver.setDelegate(self, queue: nil)
    }

    // MARK: Reports

    /// Rings a call on the system's screen: the lock screen's when the device is locked.
    public func reportIncomingCall(_ call: Call, completion: @escaping @MainActor (Result<Void, CallError>) -> Void) {
        let update = Self.update(for: call)
        update.remoteHandle = Self.handle(for: call.handle)
        provider.reportNewIncomingCall(with: call.id, update: update) { error in
            let code = error.map { ($0 as NSError).code }
            Task { @MainActor in
                if let error = CallError.reportingIncomingCall(failedWith: code) {
                    completion(.failure(error))
                } else {
                    completion(.success(()))
                }
            }
        }
    }

    /// Reports a call under an identifier of its own and ends it at once, out of the system's recent calls.
    public func reportDiscardedCall(completion: @escaping @MainActor () -> Void) {
        let id = UUID()
        discardedCalls.insert(id)
        applyRecents()
        let update = CXCallUpdate()
        update.remoteHandle = CXHandle(type: .generic, value: id.uuidString)
        update.localizedCallerName = placeholderCallerName
        Self.setFeatures(of: update)
        provider.reportNewIncomingCall(with: id, update: update) { _ in
            Task { @MainActor in
                self.provider.reportCall(with: id, endedAt: nil, reason: .failed)
                self.discardedCalls.remove(id)
                self.applyRecents()
                completion()
            }
        }
    }

    /// The other side answered this device's call: the screen says it's connecting.
    public func reportConnecting(_ id: UUID) {
        guard outgoingCalls[id] != nil else { return }
        provider.reportOutgoingCall(with: id, startedConnectingAt: nil)
    }

    /// The call connected: its timer starts from `date`, and a held Accept is let go.
    public func reportConnected(_ id: UUID, at date: Date) {
        if outgoingCalls[id] != nil {
            provider.reportOutgoingCall(with: id, connectedAt: date)
        } else {
            connectedDates[id] = date
            fulfillHeldAnswer(of: id, connectedAt: date)
        }
    }

    /// The call ended other than by the person here.
    public func reportEnded(_ id: UUID, reason: CallEndReason, at date: Date) {
        takeHeldAnswer(of: id)?.fail()
        provider.reportCall(with: id, endedAt: date, reason: Self.endedReason(for: reason))
        forget(id)
    }

    /// Shows the call's name and video as they are now, for a call the system has.
    public func reportUpdated(_ call: Call) {
        guard controller.callObserver.calls.contains(where: { $0.uuid == call.id }) else { return }
        provider.reportCall(with: call.id, updated: Self.update(for: call))
    }

    // MARK: Requests

    /// Asks the system to start this device's call; it performs ``CallSystemAction/start(_:)`` once it has.
    public func requestStart(_ call: Call) async throws(CallError) {
        outgoingCalls[call.id] = call
        let action = CXStartCallAction(call: call.id, handle: Self.handle(for: call.handle))
        action.isVideo = call.hasVideo
        do {
            try await request(action)
        } catch {
            forget(call.id)
            throw error
        }
    }

    /// Asks the system to answer the call.
    public func requestAnswer(_ id: UUID) async throws(CallError) {
        try await request(CXAnswerCallAction(call: id))
    }

    /// Asks the system to end the call.
    public func requestEnd(_ id: UUID) async throws(CallError) {
        try await request(CXEndCallAction(call: id))
    }

    /// Asks the system to hold or resume the call.
    public func requestHold(_ isOnHold: Bool, for id: UUID) async throws(CallError) {
        if isOnHold {
            requestedHolds.insert(id)
        }
        try await request(CXSetHeldCallAction(call: id, onHold: isOnHold))
    }

    /// Asks the system to mute or unmute the call.
    public func requestMute(_ isMuted: Bool, for id: UUID) async throws(CallError) {
        try await request(CXSetMutedCallAction(call: id, muted: isMuted))
    }

    func request(_ action: CXCallAction) async throws(CallError) {
        do {
            try await controller.request(CXTransaction(action: action))
        } catch {
            throw CallError.request(failedWith: (error as NSError).code)
        }
    }

    // MARK: Bookkeeping

    /// The call is off the system's screen.
    func forget(_ id: UUID) {
        outgoingCalls[id] = nil
        connectedDates[id] = nil
        requestedHolds.remove(id)
        systemHeldCalls.remove(id)
    }

    /// The system's recent calls as the app configured them, except while a discarded call is up. Set only when
    /// that changes: each new configuration goes to the system's call service, which resets the provider when it's
    /// down.
    func applyRecents() {
        let includes = includesCallsInRecents && discardedCalls.isEmpty
        guard provider.configuration.includesCallsInRecents != includes else { return }
        let configuration = provider.configuration.copy() as? CXProviderConfiguration ?? provider.configuration
        configuration.includesCallsInRecents = includes
        provider.configuration = configuration
    }

    /// Holds the system's Accept until the call connects, or until shortly before CallKit would end the call for
    /// it: then the call's timer starts early, and the call goes on. A call that connected already is let go at
    /// once.
    func holdAnswer(_ action: CXAnswerCallAction) {
        let id = action.callUUID
        if let date = connectedDates[id] {
            action.fulfill(withDateConnected: date)
            return
        }
        takeHeldAnswer(of: id)?.fulfill(withDateConnected: Date())
        let wait = Duration.seconds(max(0, action.timeoutDate.timeIntervalSinceNow)) - Self.answerTimeoutMargin
        let deadline = Task { [weak self] in
            try? await Task.sleep(for: max(.zero, wait))
            guard !Task.isCancelled else { return }
            self?.fulfillHeldAnswer(of: id, connectedAt: Date())
        }
        heldAnswers[id] = (action, deadline)
    }

    func fulfillHeldAnswer(of id: UUID, connectedAt date: Date) {
        takeHeldAnswer(of: id)?.fulfill(withDateConnected: date)
    }

    func takeHeldAnswer(of id: UUID) -> CXAnswerCallAction? {
        guard let held = heldAnswers.removeValue(forKey: id) else { return nil }
        held.deadline.cancel()
        return held.action
    }

    /// Takes off hold the calls the system held for another call, once no other call is going.
    func resumeSystemHeldCalls() {
        let observed = controller.callObserver.calls.map {
            HeldCallRecovery.ObservedCall(id: $0.uuid, hasEnded: $0.hasEnded, isOnHold: $0.isOnHold)
        }
        for id in HeldCallRecovery.callsToResume(systemHeld: systemHeldCalls, observed: observed) {
            log.info("Call \(redacted: id) held for another call, which ended: taken off hold")
            Task {
                do throws(CallError) {
                    try await request(CXSetHeldCallAction(call: id, onHold: false))
                } catch {
                    log.warning("The system kept call \(redacted: id) on hold: \(error)")
                }
            }
        }
    }

    func perform(_ action: CallSystemAction) -> Bool {
        actionHandler?(action) ?? false
    }

    // MARK: Mapping

    static func handle(for handle: CallHandle) -> CXHandle {
        let type: CXHandle.HandleType = switch handle.kind {
        case .generic: .generic
        case .phoneNumber: .phoneNumber
        case .emailAddress: .emailAddress
        }
        return CXHandle(type: type, value: handle.value)
    }

    static func update(for call: Call) -> CXCallUpdate {
        let update = CXCallUpdate()
        update.localizedCallerName = call.displayName
        update.hasVideo = call.hasVideo
        setFeatures(of: update)
        return update
    }

    /// Calls can be held, one person at a time, with no keypad.
    static func setFeatures(of update: CXCallUpdate) {
        update.supportsHolding = true
        update.supportsGrouping = false
        update.supportsUngrouping = false
        update.supportsDTMF = false
    }

    static func endedReason(for reason: CallEndReason) -> CXCallEndedReason {
        switch SystemEndReason(reason) {
        case .remoteEnded: .remoteEnded
        case .unanswered: .unanswered
        case .failed: .failed
        case .answeredElsewhere: .answeredElsewhere
        case .declinedElsewhere: .declinedElsewhere
        }
    }
}
#endif
