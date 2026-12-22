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
/// activates the session itself. CallKit runs only on iOS, where `init(configuration:)` makes the system's call
/// screen; the rules it keeps don't depend on it, so they're tested anywhere.
@MainActor
public final class CallKitSystem: NSObject, CallSystem {
    /// Where the system hands what it performs; the ``CallCenter`` sets it.
    public var actionHandler: (@MainActor (CallSystemAction) -> Bool)?

    let service: any CallScreenService
    /// Whether the app's configuration keeps calls in the system's recent calls.
    let includesCallsInRecents: Bool
    let placeholderCallerName: String?
    let stopwatch: Stopwatch
    let now: @Sendable () -> Date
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

    /// Creates the system's call screen over `service`.
    ///
    /// - Parameters:
    ///   - service: The system's call service: CallKit's on a device, a fake in tests. Its recent calls setting, as
    ///     it is now, is the app's.
    ///   - placeholderCallerName: The name shown for the moment a call that ends at once is up.
    ///   - clock: The clock that times a held Accept's limit and a held call's resume.
    ///   - now: The date a call connects at when its Accept is let go without it.
    ///   - log: Where it writes, under "calls.callkit".
    init(
        service: any CallScreenService,
        placeholderCallerName: String?,
        clock: some Clock<Duration>,
        now: @escaping @Sendable () -> Date,
        log: Log
    ) {
        self.service = service
        includesCallsInRecents = service.includesCallsInRecents
        self.placeholderCallerName = placeholderCallerName
        stopwatch = Stopwatch(clock)
        self.now = now
        var log = log
        log.category = "calls.callkit"
        self.log = log
        super.init()
    }

    // MARK: Reports

    /// Rings a call on the system's screen: the lock screen's when the device is locked.
    public func reportIncomingCall(_ call: Call, completion: @escaping @MainActor (Result<Void, CallError>) -> Void) {
        var screen = Self.screen(for: call)
        screen.handle = call.handle
        let isNew = appCalls.insert(call.id).inserted
        log.debug("Reporting call \(redacted: call.id) to CallKit, new: \(isNew)")
        let domain = service.incomingCallErrorDomain
        service.reportIncomingCall(call.id, showing: screen) { error in
            if let failure = CallError.reportingIncomingCall(failedWith: error, domain: domain) {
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

    /// Reports a call under an identifier of its own and ends it at once, out of the system's recent calls.
    public func reportDiscardedCall(completion: @escaping @MainActor () -> Void) {
        let id = UUID()
        log.debug("Reporting call \(redacted: id) to CallKit, to end it at once")
        discardedCalls.insert(id)
        applyRecents()
        let screen = CallScreen(handle: CallHandle(id.uuidString), displayName: placeholderCallerName)
        service.reportIncomingCall(id, showing: screen) { _ in
            self.service.reportEnded(id, at: nil, reason: .failed)
            self.discardedCalls.remove(id)
            self.applyRecents()
            completion()
        }
    }

    /// The other side answered this device's call: the screen says it's connecting.
    public func reportConnecting(_ id: UUID) {
        guard outgoingCalls[id] != nil else { return }
        log.debug("Call \(redacted: id) shows connecting")
        service.reportConnecting(id)
    }

    /// The call connected: its timer starts from `date`, and a held Accept is let go.
    public func reportConnected(_ id: UUID, at date: Date) {
        if outgoingCalls[id] != nil {
            log.debug("Call \(redacted: id) shows connected")
            service.reportConnected(id, at: date)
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
        service.reportEnded(id, at: date, reason: SystemEndReason(reason))
        forget(id)
    }

    /// Shows the call's name and video as they are now, for a call the system has.
    public func reportUpdated(_ call: Call) {
        guard service.observedCalls.contains(where: { $0.id == call.id }) else {
            log.debug("CallKit doesn't have call \(redacted: call.id): its update isn't reported")
            return
        }
        log.debug("Reporting how call \(redacted: call.id) shows to CallKit")
        service.reportUpdated(call.id, showing: Self.screen(for: call))
    }

    // MARK: Requests

    /// Hands the request to CallKit as a transaction. A start is done once the system performs
    /// ``CallSystemAction/start(_:)``.
    public func request(
        _ request: CallSystemRequest,
        completion: @escaping @MainActor @Sendable (Result<Void, CallError>) -> Void
    ) {
        if case .start(let call) = request {
            outgoingCalls[call.id] = call
            appCalls.insert(call.id)
        }
        log.debug("Asking CallKit to \(public: request.logName) call \(redacted: request.callID)")
        submit(request) { result in
            if case .failure = result, case .start(let call) = request {
                self.forget(call.id)
            }
            completion(result)
        }
    }

    /// Hands `request` to CallKit before it returns, and calls `completion` once CallKit has done it or refused.
    func submit(
        _ request: CallSystemRequest,
        completion: @escaping @MainActor @Sendable (Result<Void, CallError>) -> Void
    ) {
        let domain = service.requestErrorDomain
        service.request(request) { error in
            if let error {
                let failure = CallError.request(failedWith: error, domain: domain)
                self.log.debug("CallKit refused a transaction: \(error), so \(failure)")
                completion(.failure(failure))
            } else {
                completion(.success(()))
            }
        }
    }

    /// How `call` shows on the system's screen, leaving its handle as the system has it.
    static func screen(for call: Call) -> CallScreen {
        CallScreen(displayName: call.displayName, hasVideo: call.hasVideo)
    }
}

/// The system's Accept of a call, held until the call connects, with the task that lets it go before CallKit's
/// timeout.
@MainActor
struct HeldAnswer {
    let answer: any CallScreenAnswer
    let deadline: Task<Void, Never>

    /// Lets the Accept go: the call's timer counts from `date`.
    func letGo(connectedAt date: Date) {
        deadline.cancel()
        answer.fulfill(connectedAt: date)
    }

    /// Fails the Accept: the call ended before it connected.
    func fail() {
        deadline.cancel()
        answer.fail()
    }

    /// Drops the Accept without an answer: CallKit gave up on it.
    func drop() {
        deadline.cancel()
    }
}
