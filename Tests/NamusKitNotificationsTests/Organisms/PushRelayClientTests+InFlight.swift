import Foundation
import NamusKitCoreTesting
import Testing
@testable import NamusKitNotifications

// Requests in flight together: a rekey answer that comes late, to a request sealed before another moved the key on,
// never moves the key back.

extension PushRelayClientTests {
    @Test func aLateRekeyAnswerLeavesTheKeyWhereARequestMeanwhileMovedIt() async throws {
        // Both requests go sealed to key 1. The first to reach the relay waits for its rekey answer, while the other
        // takes a rekey to key 2, asks once more, and takes another to key 3.
        let relayClock = ManualClock()
        let relay = ScriptedPushRelay(
            keyIDs: [1, 2, 3],
            replies: [.delayed(.answer("rekey"), after: .seconds(1)), .answer("rekey"), .answer("rekey")],
            clock: relayClock
        )
        let client = client(relay)

        let (other, late) = await withTaskGroup(of: PushRelayClient.Outcome.self) { group in
            group.addTask { await client.send(operation: "push") }
            group.addTask { await client.send(operation: "push") }
            let other = await group.next()
            await relayClock.waitForSleepers(count: 1)
            relayClock.advance(by: .seconds(1))
            return (other, await group.next())
        }

        #expect(try result(of: #require(other)) == "rekey")
        #expect(try result(of: #require(late)) == "ok")
        #expect(relay.received.map(\.keyID) == [1, 1, 2, 3])
        #expect(client.sealingKey.id == 3)
        #expect(store.load("notifications.push-relay.key") == Data([3]))
    }
}
