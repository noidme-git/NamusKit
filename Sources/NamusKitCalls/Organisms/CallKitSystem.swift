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
    /// The app's calls on the system's screen, either way, until they end: a hold for any other call on the device
    /// is one for a call that isn't the app's.
    var appCalls: Set<UUID> = []
    /// Each call's Accept, held until the call connects.
    var heldAnswers = HeldAnswers<HeldAnswer>()
    /// Calls held for a call that isn't the app's, such as a phone call, until they're given back.
    var systemHeldCalls: Set<UUID> = []
    /// Calls reported only to be ended: the system's recent calls are off while one is up.
    var discardedCalls: Set<UUID> = []

    /// After the last other call ends, the system's own "off hold" has this long to come.
    static let resumeDelay: Duration = .milliseconds(500)

    /// Creates the system's call screen.
    ///
    /// - Parameters:
    ///   - configuration: What calls can do and how they show: video, how many at once (one call group without call
    ///     waiting, two with), handle types, ringtone, icon, and whether the system's recent calls keep them.
    ///   - placeholderCallerName: The name shown for the moment a call that ends at once is up, for a VoIP push
    ///     with no call to ring; nil shows no name.
    ///   - log: Where it writes what it tells and asks CallKit and what CallKit does, under "calls.callkit", with call
    ///     identifiers redacted and never a handle or a name.
    public init(configuration: CXProviderConfiguration, placeholderCallerName: String? = nil, log: Log = .disabled) {
        provider = CXProvider(configuration: configuration)
        includesCallsInRecents = configuration.includesCallsInRecents
        self.placeholderCallerName = placeholderCallerName
        var log = log
        log.category = "calls.callkit"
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
        let isNew = appCalls.insert(call.id).inserted
        log.debug("Reporting call \(redacted: call.id) to CallKit, new: \(isNew)")
        provider.reportNewIncomingCall(with: call.id, update: update) { error in
            let error = error.map { $0 as NSError }
            Task { @MainActor in
                if let failure = CallError.reportingIncomingCall(failedWith: error, domain: CXErrorDomainIncomingCall) {
                    self.log.debug("CallKit didn't ring call \(redacted: call.id): \(error), so \(failure)")
                    if isNew {
                        self.forget(call.id)
                    }
                    completion(.failure(failure))
                } else {
                    self.log.debug("CallKit rings call \(redacted: call.id)")
                    completion(.success(()))
                }
            }
        }
    }

    /// Reports a call under an identifier of its own and ends it at once, out of the system's recent calls.
    public func reportDiscardedCall(completion: @escaping @MainActor () -> Void) {
        let id = UUID()
        log.debug("Reporting call \(redacted: id) to CallKit, to end it at once")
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
        log.debug("Call \(redacted: id) shows connecting")
        provider.reportOutgoingCall(with: id, startedConnectingAt: nil)
    }

    /// The call connected: its timer starts from `date`, and a held Accept is let go.
    public func reportConnected(_ id: UUID, at date: Date) {
        if outgoingCalls[id] != nil {
            log.debug("Call \(redacted: id) shows connected")
            provider.reportOutgoingCall(with: id, connectedAt: date)
        } else if let answer = heldAnswers.connect(id, at: date) {
            log.debug("Call \(redacted: id) connected: its held Accept is let go")
            answer.letGo(connectedAt: date)
        } else {
            log.debug("Call \(redacted: id) connected before the system's Accept: it's let go as it comes")
        }
    }

    /// The call ended other than by the person here.
    public func reportEnded(_ id: UUID, reason: CallEndReason, at date: Date) {
        log.debug("Reporting call \(redacted: id) ended to CallKit: \(public: reason.logName)")
        provider.reportCall(with: id, endedAt: date, reason: Self.endedReason(for: reason))
        forget(id)
    }

    /// Shows the call's name and video as they are now, for a call the system has.
    public func reportUpdated(_ call: Call) {
        guard controller.callObserver.calls.contains(where: { $0.uuid == call.id }) else {
            log.debug("CallKit doesn't have call \(redacted: call.id): its update isn't reported")
            return
        }
        log.debug("Reporting how call \(redacted: call.id) shows to CallKit")
        provider.reportCall(with: call.id, updated: Self.update(for: call))
    }

    // MARK: Requests

    /// Hands the request to CallKit as a transaction. A start is done once the system performs
    /// ``CallSystemAction/start(_:)``.
    public func request(
        _ request: CallSystemRequest,
        completion: @escaping @MainActor @Sendable (Result<Void, CallError>) -> Void
    ) {
        let action: CXCallAction
        switch request {
        case .start(let call):
            outgoingCalls[call.id] = call
            appCalls.insert(call.id)
            let start = CXStartCallAction(call: call.id, handle: Self.handle(for: call.handle))
            start.isVideo = call.hasVideo
            action = start
        case .answer(let id):
            action = CXAnswerCallAction(call: id)
        case .end(let id):
            action = CXEndCallAction(call: id)
        case .setHeld(let id, let isOnHold):
            action = CXSetHeldCallAction(call: id, onHold: isOnHold)
        case .setMuted(let id, let isMuted):
            action = CXSetMutedCallAction(call: id, muted: isMuted)
        }
        log.debug("Asking CallKit to \(public: request.logName) call \(redacted: request.callID)")
        submit(action) { result in
            if case .failure = result, case .start(let call) = request {
                self.forget(call.id)
            }
            completion(result)
        }
    }

    /// Hands `action` to CallKit before it returns, and calls `completion` once CallKit has done it or refused.
    func submit(_ action: CXCallAction, completion: @escaping @MainActor @Sendable (Result<Void, CallError>) -> Void) {
        controller.request(CXTransaction(action: action)) { error in
            let error = error.map { $0 as NSError }
            Task { @MainActor in
                if let error {
                    let failure = CallError.request(failedWith: error, domain: CXErrorDomainRequestTransaction)
                    self.log.debug("CallKit refused a transaction: \(error), so \(failure)")
                    completion(.failure(failure))
                } else {
                    completion(.success(()))
                }
            }
        }
    }

    // MARK: Bookkeeping

    /// The call is off the system's screen: a held Accept of it fails.
    func forget(_ id: UUID) {
        heldAnswers.end(id)?.fail()
        outgoingCalls[id] = nil
        appCalls.remove(id)
        systemHeldCalls.remove(id)
    }

    /// The system's recent calls as the app configured them, except while a discarded call is up. Set only when
    /// that changes: each new configuration goes to the system's call service, which resets the provider when it's
    /// down.
    func applyRecents() {
        let includes = includesCallsInRecents && discardedCalls.isEmpty
        guard provider.configuration.includesCallsInRecents != includes else { return }
        log.debug("The system's recent calls keep calls: \(includes)")
        let configuration = provider.configuration.copy() as? CXProviderConfiguration ?? provider.configuration
        configuration.includesCallsInRecents = includes
        provider.configuration = configuration
    }

    /// Holds the system's Accept until the call connects, or until shortly before CallKit would end the call for
    /// it: then the call's timer starts early, and the call goes on. A call that connected already is let go at
    /// once.
    func holdAnswer(_ action: CXAnswerCallAction) {
        let id = action.callUUID
        if let date = heldAnswers.connectedDate(of: id) {
            log.debug("Call \(redacted: id) connected already: its Accept is let go at once")
            action.fulfill(withDateConnected: date)
            return
        }
        let wait = HeldAnswers<HeldAnswer>.wait(until: action.timeoutDate, now: Date())
        log.debug("Holding the Accept of call \(redacted: id) until it connects, for at most \(wait)")
        let deadline = Task { [weak self] in
            do {
                try await Task.sleep(for: wait)
            } catch {
                return
            }
            // Let go meanwhile, on the main actor, after the sleep ended.
            guard !Task.isCancelled, let self, let answer = self.heldAnswers.release(id) else { return }
            self.log.notice("Call \(redacted: id) didn't connect before CallKit's limit: its Accept is let go")
            answer.letGo(connectedAt: Date())
        }
        heldAnswers.hold(HeldAnswer(action: action, deadline: deadline), for: id)?.letGo(connectedAt: Date())
    }

    /// Takes off hold the calls the system held for another call, once no other call is going.
    func resumeSystemHeldCalls() {
        for id in HeldCallRecovery.callsToResume(systemHeld: systemHeldCalls, observed: observedCalls) {
            log.info("Call \(redacted: id) held for another call, which ended: taken off hold")
            let log = log
            submit(CXSetHeldCallAction(call: id, onHold: false)) { result in
                if case .failure(let error) = result {
                    log.warning("The system kept call \(redacted: id) on hold: \(error)")
                }
            }
        }
    }

    func perform(_ action: CallSystemAction) -> Bool {
        actionHandler?(action) ?? false
    }

    /// The device's calls as the system's call observer sees them.
    var observedCalls: [HeldCallRecovery.ObservedCall] {
        controller.callObserver.calls.map {
            HeldCallRecovery.ObservedCall(id: $0.uuid, hasEnded: $0.hasEnded, isOnHold: $0.isOnHold)
        }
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
/// The system's Accept of a call, held until the call connects, with the task that lets it go before CallKit's
/// timeout.
struct HeldAnswer {
    let action: CXAnswerCallAction
    let deadline: Task<Void, Never>

    /// Lets the Accept go: the call's timer counts from `date`.
    func letGo(connectedAt date: Date) {
        deadline.cancel()
        action.fulfill(withDateConnected: date)
    }

    /// Fails the Accept: the call ended before it connected.
    func fail() {
        deadline.cancel()
        action.fail()
    }

    /// Drops the Accept without an answer: CallKit gave up on it.
    func drop() {
        deadline.cancel()
    }
}
#endif
