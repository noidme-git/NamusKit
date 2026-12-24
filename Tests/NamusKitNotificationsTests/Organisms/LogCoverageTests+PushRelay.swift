import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitTesting
import NamusKitWire
import Testing
@testable import NamusKitNotifications

// The log coverage of the push relay client: what came of each request, as outcomes and sizes, and the clock and key
// moves it makes itself. Never a request's fields, its ID, a body, an answer, a key or a label.

extension LogCoverageTests {
    /// A client of `relay` that logs to the test's sink, dated at the relay's time.
    func pushRelayClient(_ relay: ScriptedPushRelay) -> PushRelayClient {
        PushRelayClient(
            configuration: relay.configuration(),
            route: relay.stub.makeRoute(),
            store: InMemoryKeyValueStore(),
            clock: ManualClock(),
            now: { Date(timeIntervalSince1970: TimeInterval(ScriptedPushRelay.time)) },
            log: log
        )
    }

    /// What the push relay client wrote under its own category.
    var pushRelayEntries: [Written] {
        sink.entries.filter { $0.category == "notifications.push-relay" }.map(Written.init)
    }

    /// Expects the test to have logged, every entry to be the client's or its API client's, and no message to show
    /// `sent`, an ID the relay opened, the relay's keys, the labels or anything of a request's or an answer's JSON.
    func expectNothingSecret(
        from relay: ScriptedPushRelay,
        sent: [String],
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let ids = relay.received.compactMap(\.id).flatMap { [Hex.encode($0), Base64URL.encode($0)] }
        let keys = relay.server.serverKeys.map(\.key.rawRepresentation)
            .flatMap { [Hex.encode($0), Base64URL.encode($0)] }
        let secrets = sent + ids + keys + ["example-push", "{\"", "\"result\"", "taken"]
        #expect(sink.entries.isEmpty == false, sourceLocation: sourceLocation)
        for entry in sink.entries {
            #expect(
                ["notifications.push-relay", "api"].contains(entry.category),
                "\(entry.category)",
                sourceLocation: sourceLocation
            )
            for secret in secrets {
                #expect(entry.message.contains(secret) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }

    // MARK: Push relay

    @Test func aPushRelayClientLogsWhatCameOfEachRequestAsOutcomesAndSizes() async {
        struct Unavailable: Error {}
        let relay = ScriptedPushRelay(replies: [
            .answer("taken"),
            .response(.status(200, body: Data(repeating: 0x5A, count: 256))),
            .response(.status(502)),
            .response(.failure(.cannotConnectToHost))
        ])
        let client = pushRelayClient(relay)
        let fields: [String: JSONValue] = ["to": .string("person-7"), "token": .string("0001abcdef7f80ff")]
        let requestID = Data(100..<116)

        for _ in 0..<4 {
            _ = await client.send(fields, operation: "push", requestID: requestID)
        }
        _ = await client.send(fields, operation: "push", requestID: Data(0..<3))
        _ = await client.send(operation: "push") { _ in throw Unavailable() }
        _ = await client.send(["fill": .string(String(repeating: "a", count: 7_000))], operation: "push")

        let category = "notifications.push-relay"
        let noAnswer = "No sealed answer from the push relay; the request may have arrived"
        let failed = "The push relay's request failed"
        #expect(pushRelayEntries == [
            Written(.info, category, "The push relay answered, 34 bytes"),
            Written(.debug, category, "The push relay's answer of 256 bytes didn't open"),
            Written(.warning, category, "\(noAnswer): true"),
            Written(.debug, category, "\(failed): APIError.unacceptableStatus 502"),
            Written(.warning, category, "\(noAnswer): true"),
            Written(.debug, category, "\(failed): APIError.connectionFailed NSURLErrorDomain -1004"),
            Written(.warning, category, "\(noAnswer): false"),
            Written(.error, category, "Sent nothing to the push relay: invalid request ID"),
            Written(.error, category, "Sent nothing to the push relay: fields unavailable"),
            Written(.error, category, "Sent nothing to the push relay: too large")
        ])
        expectEntry(.info, "api", "succeeded after 1 attempt(s)")
        expectNothingSecret(
            from: relay,
            sent: ["person-7", "0001abcdef7f80ff", Hex.encode(requestID), Base64URL.encode(requestID)]
        )
    }

    @Test func aPushRelayClientLogsTheClockOffsetAndKeyMovesButNeverTheKeys() async {
        let relay = ScriptedPushRelay(
            keyIDs: [1, 2],
            replies: [.answer("clock"), .answer("ok"), .answer("rekey"), .answer("ok"), .answer("rekey")],
            time: { ScriptedPushRelay.time + 120 }
        )
        let client = pushRelayClient(relay)

        for _ in 0..<3 {
            _ = await client.send(operation: "hello")
        }

        let category = "notifications.push-relay"
        #expect(pushRelayEntries == [
            Written(.warning, category, "The push relay's clock is 120 s from the device's"),
            Written(.debug, category, "Asking the push relay once more"),
            Written(.info, category, "The push relay answered, 31 bytes"),
            Written(.notice, category, "The push relay has moved to its next pinned key"),
            Written(.debug, category, "Asking the push relay once more"),
            Written(.info, category, "The push relay answered, 31 bytes"),
            Written(.warning, category, "The push relay has moved to a key that isn't pinned"),
            Written(.info, category, "The push relay answered, 34 bytes")
        ])
        expectNothingSecret(from: relay, sent: [])
    }
}
