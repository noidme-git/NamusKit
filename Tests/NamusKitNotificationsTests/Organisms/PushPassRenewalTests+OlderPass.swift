import Foundation
import Testing
@testable import NamusKitNotifications

// A pass made while the device's clock was fast, before the relay said so, and made again after: its holder may keep
// the first, which is dated later than the one made again, so a revoke's line matters until that one has lapsed.

extension PushPassRenewalTests {
    @Test func aRevokesLineMattersUntilAnOlderPassDatedLaterThanTheLastHasLapsed() async throws {
        // The device's clock is 30 days fast: the first pass is dated day 30 by the relay's clock, and lapses on day
        // 430. Once the relay says so, the pass is made again, dated day 0.
        let fixture = try await makeFixture([Self.noJitter], replies: [
            .answer("clock", time: ScriptedPushRelay.time - 30 * Self.day),
            .answer("ok"),
            .answer("ok", fields: ["gen": .string("g1")]),
            .answer("ok", fields: ["gen": .string("g1")]),
            .answer("ok", fields: ["gen": .string("g2")])
        ])
        _ = await fixture.client.send(operation: "hello")
        try #require(await fixture.book.renewDue().keys.contains(Self.noJitter))
        // Revoked on day 1; refreshed on day 340, before the relay would drop it, the line is kept to day 739.
        fixture.advance(days: 1)
        await fixture.book.revoke(Self.noJitter)
        fixture.advance(days: 339)
        _ = await fixture.book.renewDue()
        try #require(fixture.lineRequests.count == 2)

        // On day 410 the relay has started afresh, while the first pass may still wake the device.
        fixture.advance(days: 70)
        _ = await fixture.book.renewDue()

        let operations = fixture.relay.received.map { $0.fields["op"] }
        #expect(operations == [.string("hello"), .string("hello"), .string("set"), .string("set"), .string("hello"),
                               .string("set")])
    }
}
