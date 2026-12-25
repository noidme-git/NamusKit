import Foundation
import NamusKitCore
import Testing
@testable import NamusKitNotifications

// The public pass in a data wipe: its lines are kept, released and denied under the audience the pass carries, as a
// person's are, so the withdrawal leaves no public pass counting that the relay should stop.

extension PushPassWithdrawTests {
    static let messages = PushClasses(rawValue: 1 << 4)
    /// The key the tests bind public passes to: 32 bytes no one uses.
    static let boundKey = Data(repeating: 0xC0, count: 32)

    @Test func aWipeReleasesTheLineOfAPublicPassRevokedBefore() async throws {
        let fixture = PushPassBookFixture(policy: PassPolicy(requestSpacing: .zero))
        await fixture.giveTokens()
        let first = try await fixture.book.pass(for: .everyone, classes: Self.messages, boundTo: Self.boundKey)
        let revoked = try #require(PassAudience(bytes: fixture.open(first).audience))
        await fixture.book.revoke(.everyone)
        let next = try await fixture.book.pass(for: .everyone, classes: Self.messages, boundTo: Self.boundKey)
        let current = try #require(PassAudience(bytes: fixture.open(next).audience))
        fixture.advance(days: 1)

        let report = await Wipe(fixture).wipe.run()

        #expect(report.isComplete)
        let requests = fixture.lineRequests
        try #require(requests.count == 3)
        let notBefore = try #require(requests[1].timestamp)
        #expect(requests[1].fields["not_before"] == .number(Double(notBefore)))
        #expect(try fixture.open(next).madeAt < notBefore)
        #expect(try await entries(of: requests[2], on: fixture, for: [revoked, current]) == [
            revoked: ["deny": false, "quiet_until": 0, "until": 0]
        ])
    }

    @Test func aPublicPassDatedAfterTheTimeTheRelayTookIsDeniedUnderTheAudienceItCarries() async throws {
        // The device's clock is 30 days fast: the first public pass is dated day 30 by the relay's clock, the one made
        // again once the relay answers the book day 0, and the wipe runs on day 1.
        let fixture = PushPassBookFixture(
            relayClockAhead: -30 * PushPassBookFixture.day,
            policy: PassPolicy(requestSpacing: .zero)
        )
        await fixture.giveTokens()
        let first = try await fixture.book.pass(for: .everyone, classes: Self.messages, boundTo: Self.boundKey)
        let carried = try #require(PassAudience(bytes: fixture.open(first).audience))
        try #require(await fixture.book.renewDue().keys.contains(.everyone))
        fixture.advance(days: 1)

        let report = await Wipe(fixture).wipe.run()

        #expect(report.isComplete)
        let requests = fixture.lineRequests
        try #require(requests.count == 2)
        let until = try #require(requests[1].timestamp) + Self.lineLife
        #expect(try await entries(of: requests[1], on: fixture, for: [carried]) == [
            carried: ["deny": true, "quiet_until": 0, "until": .number(Double(until))]
        ])
    }
}
