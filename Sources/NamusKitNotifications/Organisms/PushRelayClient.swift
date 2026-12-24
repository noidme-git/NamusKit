import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitWire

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
/// The client never retries: only the caller knows whether its request may go twice.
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
    }

    /// What a request's fields are made for: its operation, its ID and the time it's stamped with, which a request
    /// that signs its fields covers.
    public struct Request: Sendable, Equatable {
        /// The operation, sent as `"op"`.
        public let operation: String
        /// The request's 16-byte ID, sent as `"id"` in unpadded base64url; its answer is bound to it.
        public let id: Data
        /// The time, in whole seconds since 1970, sent as `"ts"`.
        public let timestamp: Int64
    }

    private let envelope: PushEnvelope
    private let api: APIClient
    private let store: any KeyValueStore
    private let storeKey: String
    private let now: @Sendable () -> Date
    private let log: Log
    private nonisolated let keys: StateBroadcast<PushServerKey>

    /// Creates a client.
    ///
    /// - Parameters:
    ///   - configuration: The relay's endpoint, keys and labels, and how long a request waits for its answer.
    ///   - route: The network route requests take, such as a private one while the person hides their address; by
    ///     default a direct route on an ephemeral session, which keeps no cookies.
    ///   - store: Where the ID of the key requests are sealed to is saved.
    ///   - storeKey: The key it's saved under.
    ///   - clock: The clock a request's time limit is measured on.
    ///   - now: The date requests are stamped from.
    ///   - log: Where the client notes what came of its requests, under the "notifications.push-relay" category:
    ///     outcomes and sizes, never fields, bodies, answers or keys. The requests themselves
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

    /// The key requests are sealed to, then each key the client moves to, for whatever else is sealed to it.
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
        return finish(await post(operation, id: id, fields: fields, to: keys.state))
    }

    // MARK: Sending

    /// Seals and posts one request to `key`, and opens its answer.
    private func post(
        _ operation: String,
        id: Data,
        fields: @Sendable (Request) throws -> [String: JSONValue],
        to key: PushServerKey
    ) async -> Outcome {
        let request = Request(operation: operation, id: id, timestamp: Self.seconds(now()))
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
        }
    }
}
