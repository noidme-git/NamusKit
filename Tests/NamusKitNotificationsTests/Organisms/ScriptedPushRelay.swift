import Foundation
import NamusKitCoreTesting
import NamusKitTesting
import NamusKitWire
import Synchronization
@testable import NamusKitNotifications

/// A push relay behind a stub server: it opens each request with its test server, as a relay does, records what was
/// inside, and gives the replies a test scripts, in order. Once they run out it answers `ok`.
///
/// A body that doesn't open gets a bare 400, as from a relay.
final class ScriptedPushRelay: Sendable {
    /// How the relay replies to one request.
    enum Reply: Sendable {
        /// A sealed answer with `result`, the relay's time (by default its clock's) and any more fields, which win
        /// over both.
        case answer(String, time: Int64? = nil, fields: [String: JSONValue] = [:])
        /// An answer sealed with the request's own key, but bound to another request's ID.
        case answerToAnotherRequest
        /// A stub response as it is: a bare status, bytes that aren't an answer, a failed connection, or silence.
        case response(StubResponse)
        /// `reply`, given after `delay` on the relay's clock rather than at once, so a test decides when it comes.
        indirect case delayed(Reply, after: Duration)
    }

    /// A request as the relay opened it.
    struct Received: Sendable {
        /// The ID of the key it was sealed to.
        let keyID: UInt8
        /// The fields of its JSON.
        let fields: [String: JSONValue]

        /// The request's `"id"`, decoded.
        var id: Data? {
            guard case .string(let text)? = fields["id"] else { return nil }
            return try? Base64URL.decode(text)
        }

        /// The request's `"ts"`.
        var timestamp: Int64? {
            guard case .number(let number)? = fields["ts"] else { return nil }
            return Int64(exactly: number)
        }
    }

    /// The relay's clock unless a test gives it another: 1 January 2026, as the test clocks start.
    static let time: Int64 = 1_767_225_600

    /// The relay's side of the envelope, with its private keys.
    let server: TestPushServer
    /// The server the client posts to.
    let stub: StubServer
    private let script: PushRelayScript

    /// A relay holding a fresh key under each of `keyIDs`, bound to `labels`, replying with `replies` in order.
    ///
    /// - Parameters:
    ///   - time: The relay's clock, in whole seconds since 1970, which each answer gives as its `"ts"` unless the
    ///     reply sets its own; ``time`` by default.
    ///   - clock: The clock that times a delayed reply.
    init(
        keyIDs: [UInt8] = [1],
        labels: PushRelayConfiguration.Labels = .example,
        replies: [Reply] = [],
        time: @escaping @Sendable () -> Int64 = { ScriptedPushRelay.time },
        clock: some Clock<Duration> = ImmediateClock()
    ) {
        let server = TestPushServer(keyIDs: keyIDs, labels: labels)
        let script = PushRelayScript(replies)
        self.server = server
        self.script = script
        stub = StubServer(clock: clock) { request in script.reply(to: request, openedBy: server, at: time()) }
    }

    /// The requests the relay opened, in the order they came.
    var received: [Received] {
        script.received
    }

    /// The app's ID on the relay, which its public passes carry: the tests' own.
    static let appID = "example"

    /// A configuration for this relay: its endpoint, every key it holds in the order of their IDs, its labels and
    /// `appID`, the tests' own by default.
    func configuration(
        requestTimeout: Duration = .seconds(15),
        appID: String? = ScriptedPushRelay.appID
    ) -> PushRelayConfiguration {
        PushRelayConfiguration(
            endpoint: stub.baseURL.appending(path: "push/v1"),
            serverKeys: server.serverKeys,
            labels: server.labels,
            appID: appID,
            requestTimeout: requestTimeout
        )
    }
}

/// A scripted relay's replies still to give and the requests it has opened so far.
private final class PushRelayScript: Sendable {
    private struct State {
        var replies: [ScriptedPushRelay.Reply]
        var received: [ScriptedPushRelay.Received] = []
    }

    private let state: Mutex<State>

    init(_ replies: [ScriptedPushRelay.Reply]) {
        state = Mutex(State(replies: replies))
    }

    var received: [ScriptedPushRelay.Received] {
        state.withLock { $0.received }
    }

    /// Opens `request` with `server` and gives the next reply to it, from a relay whose clock reads `time`.
    func reply(to request: RecordedRequest, openedBy server: TestPushServer, at time: Int64) -> StubResponse {
        guard let opened = try? server.open(request.body),
              case .object(let fields)? = try? JSONValue(parsing: opened.json) else {
            return .status(400)
        }
        let received = ScriptedPushRelay.Received(keyID: opened.keyID, fields: fields)
        let reply = state.withLock { state in
            state.received.append(received)
            return state.replies.isEmpty ? .answer("ok") : state.replies.removeFirst()
        }
        guard let requestID = received.id else { return .status(400) }
        return Self.response(reply, requestID: requestID, opened: opened, at: time)
    }

    /// What the relay, its clock reading `relayTime`, sends for `reply` to the request `opened`, whose ID is
    /// `requestID`.
    private static func response(
        _ reply: ScriptedPushRelay.Reply,
        requestID: Data,
        opened: TestPushServer.Opened,
        at relayTime: Int64
    ) -> StubResponse {
        switch reply {
        case .answer(let result, let time, let more):
            var answer: [String: JSONValue] = [
                "result": .string(result),
                "ts": .number(Double(time ?? relayTime))
            ]
            answer.merge(more) { _, given in given }
            return sealed(answer, requestID: requestID, opened: opened)
        case .answerToAnotherRequest:
            var otherID = requestID
            otherID[otherID.startIndex] ^= 0x01
            return sealed(["result": .string("ok")], requestID: otherID, opened: opened)
        case .response(let response):
            return response
        case .delayed(let reply, let delay):
            return response(reply, requestID: requestID, opened: opened, at: relayTime).delayed(by: delay)
        }
    }

    private static func sealed(
        _ answer: [String: JSONValue],
        requestID: Data,
        opened: TestPushServer.Opened
    ) -> StubResponse {
        // swiftlint:disable:next force_try
        let json = try! CanonicalJSONEncoder().encode(.object(answer))
        let body = TestPushServer.sealAnswer(json, requestID: requestID, answerKey: opened.answerKey)
        return .status(200, headers: ["Content-Type": "application/octet-stream"], body: body)
    }
}
