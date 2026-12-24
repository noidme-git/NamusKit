import Foundation
import NamusKitWire
import Testing
@testable import NamusKitNotifications

// Every sealed answer gives the relay's time, whatever its result: the client stamps its requests by it once it's more
// than half a minute from the time it had, so the time a request takes doesn't move the clock back and forth.

extension PushRelayClientTests {
    /// How far ahead of the device's clock the relay's is, and whether the client's clock follows it.
    static let answerTimes: [(ahead: Int64, follows: Bool)] = [
        (30, false), (-30, false), (31, true), (-31, true), (3 * 86_400, true)
    ]

    @Test(
        "An answer's time sets the client's clock once it's more than half a minute from it",
        arguments: answerTimes
    )
    func anAnswersTimeSetsTheClockPastHalfAMinute(ahead: Int64, follows: Bool) async throws {
        let relay = ScriptedPushRelay(replies: [.answer("taken")], time: { Self.deviceTime + ahead })
        let client = client(relay)

        let outcome = await client.send(operation: "push")
        _ = await client.send(operation: "hello")

        #expect(try result(of: outcome) == "taken")
        let stamped = follows ? Self.deviceTime + ahead : Self.deviceTime
        #expect(relay.received.map(\.timestamp) == [Self.deviceTime, stamped])
    }

    @Test(
        "An answer without a time the client can take leaves its clock",
        arguments: [JSONValue.string("later"), .number(1.5), .number(-1), .number(0x1p53), .null]
    )
    func anAnswerWithoutATimeLeavesTheClock(time: JSONValue) async throws {
        let relay = ScriptedPushRelay(replies: [.answer("taken", fields: ["ts": time])])
        let client = client(relay)

        _ = await client.send(operation: "push")
        _ = await client.send(operation: "hello")

        #expect(relay.received.map(\.timestamp) == [Self.deviceTime, Self.deviceTime])
    }
}
