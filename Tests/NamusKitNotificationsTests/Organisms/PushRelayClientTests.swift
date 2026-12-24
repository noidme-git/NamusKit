import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitTesting
import NamusKitWire
import Testing
@testable import NamusKitNotifications

/// The push relay client against a scripted relay on a stub server: what it posts and which answers count.
@Suite("Push relay client", .timeLimit(.minutes(1)))
struct PushRelayClientTests {
    /// The device's date: the relay's time in its answers, unless a test sets the relay's apart.
    static let deviceTime = ScriptedPushRelay.time

    let store = InMemoryKeyValueStore()

    func client(
        _ relay: ScriptedPushRelay,
        configuration: PushRelayConfiguration? = nil,
        clock: some Clock<Duration> = ManualClock()
    ) -> PushRelayClient {
        PushRelayClient(
            configuration: configuration ?? relay.configuration(),
            route: relay.stub.makeRoute(),
            store: store,
            clock: clock,
            now: { Date(timeIntervalSince1970: TimeInterval(Self.deviceTime)) }
        )
    }

    /// The `"result"` of an answer's JSON.
    func result(of outcome: PushRelayClient.Outcome) throws -> String? {
        guard case .answered(let json) = outcome, case .object(let answer) = try JSONValue(parsing: json),
              case .string(let result)? = answer["result"] else {
            return nil
        }
        return result
    }

    // MARK: Sending

    @Test func aRequestIsSealedPostedAndItsAnswerOpened() async throws {
        let relay = ScriptedPushRelay(replies: [.answer("taken")])

        let outcome = await client(relay).send(["t": .string("message")], operation: "push")

        #expect(try result(of: outcome) == "taken")
        let posted = try #require(relay.stub.requests.only)
        #expect(posted.method == .post)
        #expect(posted.url.path == "/push/v1")
        #expect(posted.body.count == 6_144)
        #expect(posted.value(forHTTPHeaderField: "Content-Type") == "application/octet-stream")
        let received = try #require(relay.received.only)
        #expect(received.keyID == 1)
        #expect(received.fields["t"] == .string("message"))
        #expect(received.fields["op"] == .string("push"))
        #expect(received.timestamp == Self.deviceTime)
    }

    @Test func theClientsIDTimeAndOperationGoOverTheCallersFields() async throws {
        let relay = ScriptedPushRelay()
        let requestID = Data(100..<116)

        _ = await client(relay).send(
            ["id": .string("mine"), "ts": .number(1), "op": .string("other"), "to": .string("someone")],
            operation: "push",
            requestID: requestID
        )

        let received = try #require(relay.received.only)
        #expect(received.id == requestID)
        #expect(received.timestamp == Self.deviceTime)
        #expect(received.fields["op"] == .string("push"))
        #expect(received.fields["to"] == .string("someone"))
        #expect(received.fields.count == 4)
    }

    @Test func eachRequestWithoutAnIDGetsAFreshOne() async throws {
        let relay = ScriptedPushRelay()
        let client = client(relay)

        _ = await client.send(operation: "hello")
        _ = await client.send(operation: "hello")

        let ids = relay.received.compactMap(\.id)
        #expect(ids.count == 2)
        #expect(ids.allSatisfy { $0.count == 16 })
        #expect(Set(ids).count == 2)
    }

    @Test func requestsAreSealedToTheKeyTheStoreSaved() async throws {
        let relay = ScriptedPushRelay(keyIDs: [1, 2])
        store.save(Data([2]), to: "notifications.push-relay.key")

        _ = await client(relay).send(operation: "hello")

        #expect(relay.received.map(\.keyID) == [2])
    }

    @Test func aSavedKeyThatIsntPinnedLeavesTheFirstPinnedKey() async throws {
        let relay = ScriptedPushRelay(keyIDs: [1, 2])
        store.save(Data([9]), to: "notifications.push-relay.key")

        _ = await client(relay).send(operation: "hello")

        #expect(relay.received.map(\.keyID) == [1])
    }

    // MARK: Not sent

    @Test func fieldsTooLongForTheFormatAreNotSent() async {
        let relay = ScriptedPushRelay()

        let outcome = await client(relay).send(["t": .string(String(repeating: "a", count: 6_100))], operation: "push")

        #expect(outcome == .notSent(reason: .tooLarge))
        #expect(relay.stub.requests.isEmpty)
    }

    @Test("A request ID that isn't 16 bytes isn't sent", arguments: [0, 15, 17])
    func aRequestIDOfAnotherSizeIsntSent(byteCount: Int) async {
        let relay = ScriptedPushRelay()

        let outcome = await client(relay).send(operation: "hello", requestID: Data(count: byteCount))

        #expect(outcome == .notSent(reason: .invalidRequestID))
        #expect(relay.stub.requests.isEmpty)
    }

    @Test func fieldsThatCantBeMadeAreNotSent() async {
        struct NoSignature: Error {}
        let relay = ScriptedPushRelay()

        let outcome = await client(relay).send(operation: "set") { _ in throw NoSignature() }

        #expect(outcome == .notSent(reason: .fieldsUnavailable))
        #expect(relay.stub.requests.isEmpty)
    }

    @Test func anEndpointThatIsntHTTPIsNotSent() async throws {
        let relay = ScriptedPushRelay()
        let configuration = PushRelayConfiguration(
            endpoint: try #require(URL(string: "ftp://\(relay.stub.host)/push/v1")),
            serverKeys: relay.server.serverKeys,
            labels: .example
        )

        let outcome = await client(relay, configuration: configuration).send(operation: "hello")

        #expect(outcome == .notSent(reason: .invalidEndpoint))
        #expect(relay.stub.requests.isEmpty)
    }

    // MARK: No answer

    @Test func aConnectionThatNeverCameUpCantHaveArrived() async {
        let relay = ScriptedPushRelay(replies: [.response(.failure(.cannotConnectToHost))])

        #expect(await client(relay).send(operation: "hello") == .noAnswer(mayHaveArrived: false))
    }

    @Test func aConnectionLostOnTheWayMayHaveArrived() async {
        let relay = ScriptedPushRelay(replies: [.response(.failure(.networkConnectionLost))])

        #expect(await client(relay).send(operation: "hello") == .noAnswer(mayHaveArrived: true))
    }

    @Test("A bare status from the relay or in front of it is no answer", arguments: [400, 429, 502, 503])
    func aBareStatusIsNoAnswer(status: Int) async {
        let relay = ScriptedPushRelay(replies: [.response(.status(status))])

        #expect(await client(relay).send(operation: "hello") == .noAnswer(mayHaveArrived: true))
    }

    @Test("Bytes that aren't a sealed answer are no answer", arguments: [0, 100, 255, 256, 257, 4_096])
    func garbageIsNoAnswer(byteCount: Int) async {
        let garbage = Data((0..<byteCount).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ 7) })
        let relay = ScriptedPushRelay(replies: [.response(.status(200, body: garbage))])

        #expect(await client(relay).send(operation: "hello") == .noAnswer(mayHaveArrived: true))
    }

    @Test func anAnswerToAnotherRequestIsNoAnswer() async {
        let relay = ScriptedPushRelay(replies: [.answerToAnotherRequest])

        #expect(await client(relay).send(operation: "hello") == .noAnswer(mayHaveArrived: true))
    }

    @Test func silenceIsNoAnswerOnceTheRequestTimeoutPasses() async {
        let clock = ManualClock()
        let relay = ScriptedPushRelay(replies: [.response(.noAnswer)])
        let client = client(relay, clock: clock)

        let outcome = Task { await client.send(operation: "hello") }
        await relay.stub.waitForRequests(count: 1)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(14))
        #expect(clock.sleeperCount == 1)
        clock.advance(by: .seconds(1))

        #expect(await outcome.value == .noAnswer(mayHaveArrived: true))
    }
}

extension Array {
    /// The one element, or nil when there are none or several.
    fileprivate var only: Element? {
        count == 1 ? first : nil
    }
}
