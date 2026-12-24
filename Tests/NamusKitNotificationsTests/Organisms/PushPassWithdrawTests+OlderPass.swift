import Foundation
import NamusKitCore
import Testing
@testable import NamusKitNotifications

// A pass made while the device's clock was fast, before the relay said so, and made again after: its holder may keep
// the first, which is dated after the time the relay takes the withdrawal at, so it still counts and its audience's
// line denies rather than being released.

extension PushPassWithdrawTests {
    @Test func anOlderPassDatedAfterTheTimeTheRelayTookIsDeniedThoughThePassMadeAgainIsDatedBefore() async throws {
        // The device's clock is 30 days fast: the first pass is dated day 30 by the relay's clock, the one made again
        // once the relay answers the book day 0, and the wipe runs on day 1. No spacing, so the denying line goes at
        // once after the withdrawal.
        let fixture = PushPassBookFixture(
            relayClockAhead: -30 * PushPassBookFixture.day,
            policy: PassPolicy(requestSpacing: .zero)
        )
        await fixture.giveTokens()
        let holder = PassAudience()
        _ = try await fixture.book.pass(for: holder, classes: Self.calls)
        try #require(await fixture.book.renewDue().keys.contains(holder))
        fixture.advance(days: 1)

        let report = await Wipe(fixture).wipe.run()

        #expect(report.isComplete)
        #expect(fixture.relay.received.first?.fields["op"] == .string("hello"))
        let requests = fixture.lineRequests
        try #require(requests.count == 2)
        #expect(requests[0].fields["not_before"] == .number(Double(try #require(requests[0].timestamp))))
        let until = try #require(requests[1].timestamp) + Self.lineLife
        #expect(try await entries(of: requests[1], on: fixture, for: [holder]) == [
            holder: ["deny": true, "quiet_until": 0, "until": .number(Double(until))]
        ])
    }
}
