import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitWire
import Synchronization

/// Asks an app's push relay for anything: each request sealed to the relay's pinned key, posted on the app's network
/// route and cut off in time, and each answer read only when it's sealed for that very request.
///
/// A request is one JSON object: the fields the app gives, with the request's ID, the time and the operation beside
/// them, as `"id"`, `"ts"` and `"op"`. The client seals it in the relay's format, which hides its size, posts it to the
/// configuration's endpoint, and opens the answer. Only an answer that opens counts: a page from something in front of
/// the relay, a body of another size or an answer to another request is no answer at all.
///
/// ```swift
/// let relay = PushRelayClient(configuration: configuration, route: route, store: settings, log: log)
///
/// switch await relay.send(["to": .object(["pass": .string(pass)])], operation: "push") {
/// case .answered(let json):
///     handle(try JSONValue(parsing: json))       // the relay's own answer
/// case .notSent:
///     break                                      // nothing left the device: try later
/// case .noAnswer(let mayHaveArrived):
///     retryLater(keepingTheSameID: mayHaveArrived)
/// }
/// ```
///
/// Each answer gives the relay's time. Once one is more than half a minute from the time the client stamps requests
/// with, the client stamps every request from then on by the relay's, so a device whose clock is wrong is still heard.
///
/// The client acts on two of the relay's results itself, and asks once more after each, at most once a request.
/// Otherwise it never retries: only the caller knows whether its request may go twice.
/// - **`clock`**: the device's clock is too far from the relay's. The client stamps every request from then on by the
///   relay's time the answer gives, and asks once more.
/// - **`rekey`**: the relay has moved to its next key. The client moves to the next pinned key, saves its ID in the
///   store so later launches start there, publishes it through ``sealingKeyUpdates()``, and asks once more, sealed to
///   it. Whatever else was sealed to the old key, such as passes given to others, is made again by its owner.
///
/// A second answer of either kind to one request still sets the time or moves the key, since it opened as the relay's
/// own, but comes back to the caller rather than asking a third time.
public actor PushRelayClient {
    /// What came of one request.
    public enum Outcome: Sendable, Equatable {
        /// The relay's answer, sealed for this request: its JSON. Only this may end the caller's retries.
        case answered(Data)
        /// Nothing left the device, for `reason`.
        case notSent(reason: NotSentReason)
        /// No sealed answer came: the relay was out of reach, something in front of it answered, the answer didn't
        /// open, or the time limit passed. `mayHaveArrived` is false only when no connection came up, so the relay
        /// can't have seen the request.
        case noAnswer(mayHaveArrived: Bool)
    }

    /// Why a request didn't leave the device.
    public enum NotSentReason: Sendable, Equatable {
        /// The closure that makes the request's fields threw, or gave a number JSON can't carry.
        case fieldsUnavailable
        /// The request's JSON is too long for the relay's format.
        case tooLarge
        /// The request ID isn't 16 bytes.
        case invalidRequestID
        /// The network route can't carry requests now, as when a private route is still starting.
        case routeUnavailable
        /// The configuration's endpoint isn't an absolute `https` or `http` URL.
        case invalidEndpoint
        /// The request couldn't be sealed or handed to the network, which isn't expected.
        case sealingFailed
        /// The push pass doesn't allow the classes the push needs, so a ``PushSender`` sent nothing.
        case notAllowedByPass
        /// The proof a push through a public pass carries isn't 32 bytes, so a ``PushSender`` sent nothing.
        case invalidProof
    }

    /// What a request's fields are made for: its operation, its ID and the time it's stamped with, which a request
    /// that signs its fields covers.
    public struct Request: Sendable, Equatable {
        /// The operation, sent as `"op"`.
        public let operation: String
        /// The request's 16-byte ID, sent as `"id"` in unpadded base64url; its answer is bound to it.
        public let id: Data
        /// The time, in whole seconds since 1970 by the relay's clock as far as its answers have told, sent as `"ts"`.
        public let timestamp: Int64
    }

    /// The relay's endpoint, keys and labels, which a pass book seals and signs for the same relay with.
    nonisolated let configuration: PushRelayConfiguration
    private let envelope: PushEnvelope
    private let api: APIClient
    private let store: any KeyValueStore
    private let storeKey: String
    private nonisolated let now: @Sendable () -> Date
    private let log: Log
    private nonisolated let keys: StateBroadcast<PushServerKey>
    /// The relay's clock less the device's, in seconds, as its answers have told.
    private nonisolated let clockOffset = Mutex<Int64>(0)
    /// How far, in seconds, an answer's time may be from the client's before the client follows it: more than the
    /// time a request takes, so its clock doesn't move back and forth.
    private static let clockSlack: Int64 = 30

    /// Creates a client.
    ///
    /// - Parameters:
    ///   - configuration: The relay's endpoint, keys and labels, and how long a request waits for its answer.
    ///   - route: The network route requests take, such as a private one while the person hides their address; by
    ///     default a direct route on an ephemeral session, which keeps no cookies.
    ///   - store: Where the ID of the key the relay moved to is saved, so later launches seal to it.
    ///   - storeKey: The key it's saved under.
    ///   - clock: The clock a request's time limit is measured on.
    ///   - now: The date requests are stamped from.
    ///   - log: Where the client notes what came of its requests, under the "notifications.push-relay" category:
    ///     outcomes, sizes, clock offsets and key moves, never fields, bodies, answers or keys. The requests themselves
    ///     are logged under "api".
    public init(
        configuration: PushRelayConfiguration,
        route: some NetworkRoute = DirectRoute(),
        store: any KeyValueStore,
        storeKey: String = "notifications.push-relay.key",
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        var log = log
        log.category = "notifications.push-relay"
        self.configuration = configuration
        envelope = PushEnvelope(labels: configuration.labels)
        api = APIClient(
            baseURL: configuration.endpoint,
            route: route,
            retryPolicy: .never,
            timeout: configuration.requestTimeout,
            maximumResponseBytes: PushEnvelope.answerByteCount,
            clock: clock,
            log: log
        )
        self.store = store
        self.storeKey = storeKey
        self.now = now
        self.log = log
        let saved = store.load(storeKey).flatMap { $0.count == 1 ? $0.first : nil }
        keys = StateBroadcast(configuration.serverKeys.first { $0.id == saved } ?? configuration.serverKeys[0])
    }

    /// The relay's key requests are sealed to now.
    public nonisolated var sealingKey: PushServerKey {
        keys.state
    }

    /// The date now by the relay's clock, as far as its answers have told: `now`, moved by the offset the last answer
    /// the client followed gave. Requests are stamped by it, and a pass book dates its passes and times its lines by
    /// it, so a device whose clock is wrong still makes what the relay takes.
    nonisolated var relayTime: Date {
        now().addingTimeInterval(TimeInterval(clockOffset.withLock { $0 }))
    }

    /// The key requests are sealed to, then each key the relay moves to, for whatever else is sealed to it.
    public nonisolated func sealingKeyUpdates() -> AsyncStream<PushServerKey> {
        keys.makeStream()
    }

    /// Sends a request with `fields`, under `requestID` or a fresh ID.
    ///
    /// - Parameters:
    ///   - fields: The operation's own fields. The client sets `"id"`, `"ts"` and `"op"` over any of the same name.
    ///   - operation: The operation, sent as `"op"`.
    ///   - requestID: The request's 16-byte ID, such as one a caller keeps for every try of one push, so the relay
    ///     can tell them apart from new pushes; nil for a fresh one.
    /// - Returns: What came of it.
    public func send(_ fields: [String: JSONValue] = [:], operation: String, requestID: Data? = nil) async -> Outcome {
        await send(operation: operation, requestID: requestID) { _ in fields }
    }

    /// Sends a request whose fields depend on its ID and time, such as fields signed over both, made again each time
    /// the request is sealed.
    ///
    /// - Parameters:
    ///   - operation: The operation, sent as `"op"`.
    ///   - requestID: The request's 16-byte ID; nil for a fresh one.
    ///   - fields: Makes the operation's own fields for the request. The client sets `"id"`, `"ts"` and `"op"` over
    ///     any of the same name. Throw to send nothing.
    /// - Returns: What came of it.
    public func send(
        operation: String,
        requestID: Data? = nil,
        fields: @Sendable (Request) throws -> [String: JSONValue]
    ) async -> Outcome {
        let id = requestID ?? Self.makeRequestID()
        guard id.count == PushEnvelope.requestIDByteCount else {
            return finish(.notSent(reason: .invalidRequestID))
        }
        var key = keys.state
        var hasAskedAfterClock = false
        var hasAskedAfterRekey = false
        while true {
            let outcome = await post(operation, id: id, fields: fields, to: key)
            let answer = RelayAnswer(outcome)
            if let relayClock = answer?.time {
                follow(relayClock, told: answer?.result == .clock)
            }
            let asksOnceMore: Bool
            switch answer?.result {
            case .clock?:
                asksOnceMore = !hasAskedAfterClock
                hasAskedAfterClock = true
            case .rekey?:
                guard let next = moveKey(from: key) else {
                    log.warning("The push relay has moved to a key that isn't pinned")
                    return finish(outcome)
                }
                key = next
                asksOnceMore = !hasAskedAfterRekey
                hasAskedAfterRekey = true
            case nil:
                return finish(outcome)
            }
            guard asksOnceMore else { return finish(outcome) }
            log.debug("Asking the push relay once more")
        }
    }

    // MARK: Sending

    /// Seals and posts one request to `key`, and opens its answer.
    private func post(
        _ operation: String,
        id: Data,
        fields: @Sendable (Request) throws -> [String: JSONValue],
        to key: PushServerKey
    ) async -> Outcome {
        let request = Request(operation: operation, id: id, timestamp: Self.seconds(relayTime))
        let json: Data
        do {
            var object = try fields(request)
            object["id"] = .string(Base64URL.encode(id))
            object["ts"] = .number(Double(request.timestamp))
            object["op"] = .string(operation)
            json = try CanonicalJSONEncoder().encode(.object(object))
        } catch {
            return .notSent(reason: .fieldsUnavailable)
        }
        let sealed: PushEnvelope.SealedRequest
        do {
            sealed = try envelope.seal(json, requestID: id, to: key)
        } catch {
            return .notSent(reason: NotSentReason(error))
        }
        let answer: Data
        do {
            answer = try await api.send(Endpoint<Data>(method: .post, path: "", body: .data(sealed.body)))
        } catch {
            log.debug("The push relay's request failed: \(error)")
            return Self.outcome(of: error)
        }
        guard let opened = sealed.openAnswer(answer) else {
            log.debug("The push relay's answer of \(answer.count) bytes didn't open")
            return .noAnswer(mayHaveArrived: true)
        }
        return .answered(opened)
    }

    /// Stamps requests by `relayClock`, the relay's time an answer gave, when the answer said the device's clock is
    /// too far from it (`told`), or when it's more than the slack from the time requests are stamped with.
    private func follow(_ relayClock: Int64, told: Bool) {
        let offset = relayClock - Self.seconds(now())
        let isFollowed = clockOffset.withLock { current in
            guard told || abs(offset - current) > Self.clockSlack else { return false }
            current = offset
            return true
        }
        if isFollowed {
            log.warning("The push relay's clock is \(offset) s from the device's")
        }
    }

    /// Moves from `key` to the next pinned key, saves and publishes it, and gives it; nil when no key follows. When
    /// another request has moved on from `key` meanwhile, it gives the key that request moved to.
    private func moveKey(from key: PushServerKey) -> PushServerKey? {
        let current = keys.state
        guard current == key else { return current }
        let pinned = configuration.serverKeys
        guard let index = pinned.firstIndex(of: key), pinned.index(after: index) < pinned.endIndex else { return nil }
        let next = pinned[pinned.index(after: index)]
        store.save(Data([next.id]), to: storeKey)
        keys.publish(next)
        log.notice("The push relay has moved to its next pinned key")
        return next
    }

    /// Logs what came of a request, once, and gives it.
    private func finish(_ outcome: Outcome) -> Outcome {
        switch outcome {
        case .answered(let json):
            log.info("The push relay answered, \(json.count) bytes")
        case .notSent(let reason):
            log.error("Sent nothing to the push relay: \(public: reason.name)")
        case .noAnswer(let mayHaveArrived):
            log.warning("No sealed answer from the push relay; the request may have arrived: \(mayHaveArrived)")
        }
        return outcome
    }

    /// What a failed post comes to.
    private static func outcome(of error: APIError) -> Outcome {
        switch error {
        case .routeUnavailable:
            .notSent(reason: .routeUnavailable)
        case .invalidURL:
            .notSent(reason: .invalidEndpoint)
        case .encodingFailed, .credentialUnavailable, .signingFailed:
            // The client's own API client has no middleware and posts bytes, so none of these is expected.
            .notSent(reason: .sealingFailed)
        case .connectionFailed:
            .noAnswer(mayHaveArrived: !error.requestWasNeverSent)
        case .timedOut, .unacceptableStatus, .decodingFailed, .responseTooLarge, .cancelled:
            .noAnswer(mayHaveArrived: true)
        }
    }

    /// A fresh request ID, from the system's secure random numbers.
    private static func makeRequestID() -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<PushEnvelope.requestIDByteCount).map { _ in UInt8.random(in: 0...255, using: &generator) })
    }

    private static func seconds(_ date: Date) -> Int64 {
        Int64(date.timeIntervalSince1970.rounded(.down))
    }
}

/// What of the relay's sealed answer its client acts on itself: the relay's time, and the two results it handles.
private struct RelayAnswer {
    enum Result {
        /// The device's clock is too far from the relay's, whose time the answer gives.
        case clock
        /// The request was sealed to a key the relay has moved on from.
        case rekey
    }

    /// The relay times the client takes: whole seconds JSON carries exactly, none before 1970. Within them neither the
    /// clock's offset nor a request's time can overflow, whatever an answer says.
    private static let relayTimes: Range<Int64> = 0..<(1 << 53)

    /// The relay's time when it answered, in whole seconds since 1970; nil when the answer gives none the client takes.
    let time: Int64?
    /// The result, when it's one the client acts on: a `clock` answer only with a time.
    let result: Result?

    /// What `outcome` carries, when it's a sealed answer with a JSON object.
    init?(_ outcome: PushRelayClient.Outcome) {
        guard case .answered(let json) = outcome, case .object(let object)? = try? JSONValue(parsing: json) else {
            return nil
        }
        if case .number(let number)? = object["ts"], let time = Int64(exactly: number),
           Self.relayTimes.contains(time) {
            self.time = time
        } else {
            time = nil
        }
        switch object["result"] {
        case .string("clock")? where time != nil: result = .clock
        case .string("rekey")?: result = .rekey
        default: result = nil
        }
    }
}

extension PushRelayClient.NotSentReason {
    /// Why sealing failed, as a reason the request wasn't sent.
    fileprivate init(_ error: PushEnvelope.SealingError) {
        switch error {
        case .tooLarge: self = .tooLarge
        case .invalidRequestID: self = .invalidRequestID
        case .sealingFailed: self = .sealingFailed
        }
    }

    /// The reason in the log's words.
    fileprivate var name: String {
        switch self {
        case .fieldsUnavailable: "fields unavailable"
        case .tooLarge: "too large"
        case .invalidRequestID: "invalid request ID"
        case .routeUnavailable: "route unavailable"
        case .invalidEndpoint: "invalid endpoint"
        case .sealingFailed: "sealing failed"
        case .notAllowedByPass: "not allowed by the pass"
        case .invalidProof: "invalid proof"
        }
    }
}
