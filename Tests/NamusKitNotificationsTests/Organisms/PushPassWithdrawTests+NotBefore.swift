import Foundation
import NamusKitCore
import Testing
@testable import NamusKitNotifications

// The releases are planned against the time the relay took the withdrawal at: a pass dated at or after it still
// counts, however long after it the wipe resumes.

extension PushPassWithdrawTests {
    @Test func aPassDatedAfterTheTimeTheRelayTookIsDeniedWhenTheWipeResumesDaysLater() async throws {
        // The device's clock is two days fast, which the relay first says when the withdrawal goes, from the next
        // launch's book: the pass made before is dated after the time the relay takes. The wipe resumes 4 days later.
        let fixture = PushPassBookFixture(replies: [
            .response(.failure(.cannotConnectToHost)),
            .answer("clock", time: ScriptedPushRelay.time - 2 * PushPassBookFixture.day),
            .answer("ok")
        ])
        await fixture.giveTokens()
        let ahead = PassAudience()
        let pass = try await fixture.book.pass(for: ahead, classes: Self.calls)
        let journal = InMemoryKeyValueStore()
        _ = await Wipe(fixture, journal: journal).wipe.run()
        let next = fixture.nextLaunch()
        _ = await next.renewDue()
        let withdrawal = try #require(fixture.lineRequests.last)
        let notBefore = try #require(withdrawal.timestamp)
        try #require(withdrawal.fields["not_before"] == .number(Double(notBefore)))
        try #require(try fixture.open(pass).madeAt > notBefore)
        fixture.advance(days: 4)

        let report = await Wipe(fixture, book: next, journal: journal).wipe.resume()

        #expect(report.isComplete)
        let denied = try #require(fixture.lineRequests.last)
        let until = try #require(denied.timestamp) + Self.lineLife
        #expect(try await entries(of: denied, on: fixture, for: [ahead]) == [
            ahead: ["deny": true, "quiet_until": 0, "until": .number(Double(until))]
        ])
    }
}
