import Foundation
@testable import NamusKitCalls

/// A system call service that records what ``CallKitSystem`` tells and asks it, and answers as a test says.
@MainActor
final class FakeCallScreenService: CallScreenService {
    enum Record: Equatable {
        case reportedIncoming(UUID, CallHandle, CallScreen)
        case reportedUpdated(UUID, CallScreen)
        case reportedConnecting(UUID)
        case reportedConnected(UUID, Date)
        case reportedEnded(UUID, Date?, SystemEndReason)
        case requested(CallSystemRequest)
        case setRecents(Bool)
    }

    static let incomingDomain = "test.incoming-call"
    static let requestDomain = "test.request-transaction"

    let incomingCallErrorDomain = FakeCallScreenService.incomingDomain
    let requestErrorDomain = FakeCallScreenService.requestDomain
    private(set) var records: [Record] = []
    /// The device's calls as the observer sees them.
    var observedCalls: [HeldCallRecovery.ObservedCall] = []
    /// What ringing a call answers: the system's refusal, or nil.
    var incomingError: NSError?
    /// What a request answers: the system's refusal, or nil.
    var requestError: NSError?

    var includesCallsInRecents: Bool {
        didSet { records.append(.setRecents(includesCallsInRecents)) }
    }

    init(includesCallsInRecents: Bool = true) {
        self.includesCallsInRecents = includesCallsInRecents
    }

    func reportIncomingCall(
        _ id: UUID,
        from handle: CallHandle,
        showing screen: CallScreen,
        completion: @escaping @MainActor @Sendable (NSError?) -> Void
    ) {
        records.append(.reportedIncoming(id, handle, screen))
        completion(incomingError)
    }

    func reportUpdated(_ id: UUID, showing screen: CallScreen) {
        records.append(.reportedUpdated(id, screen))
    }

    func reportConnecting(_ id: UUID) {
        records.append(.reportedConnecting(id))
    }

    func reportConnected(_ id: UUID, at date: Date) {
        records.append(.reportedConnected(id, date))
    }

    func reportEnded(_ id: UUID, at date: Date?, reason: SystemEndReason) {
        records.append(.reportedEnded(id, date, reason))
    }

    func request(_ request: CallSystemRequest, completion: @escaping @MainActor @Sendable (NSError?) -> Void) {
        records.append(.requested(request))
        completion(requestError)
    }
}

/// An action the system performed, which records how the app answered it.
@MainActor
final class FakeCallScreenAction: CallScreenAnswer {
    enum Answer: Equatable {
        case fulfilled
        case fulfilledConnected(Date)
        case failed
    }

    let timeoutDate: Date
    private(set) var answers: [Answer] = []

    init(timeoutDate: Date = .distantFuture) {
        self.timeoutDate = timeoutDate
    }

    func fulfill() {
        answers.append(.fulfilled)
    }

    func fulfill(connectedAt date: Date) {
        answers.append(.fulfilledConnected(date))
    }

    func fail() {
        answers.append(.failed)
    }
}
