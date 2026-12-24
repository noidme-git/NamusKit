import Foundation
import Testing
@testable import NamusKitNotifications

// A relay that starts afresh during a wipe forgets the withdrawal: no line is released, and the wipe doesn't end,
// until the relay has taken the withdrawal again.

extension PushPassWithdrawTests {
    @Test func noLineIsReleasedWhileTheRelayHasntTakenTheWithdrawal() async throws {
        // The relay takes the withdrawal, then starts afresh as the lines are released, then refuses the withdrawal
        // sent again: the lines it would release wait, as the passes they denied would count again.
        let fixture = PushPassBookFixture(replies: [
            .answer("ok", fields: ["gen": .string("g1")]),
            .answer("ok"),
            .answer("wait", fields: ["after": .number(30), "gen": .string("g2")]),
            .answer("bad")
        ])
        await fixture.giveTokens()
        let revoked = try await audiences(1, on: fixture)
        await fixture.book.revoke(revoked[0])
        fixture.advance(days: 2)
        let wipe = Wipe(fixture)
        _ = await spacing(fixture, times: 1) { await wipe.wipe.run() }
        fixture.clock.advance(by: .seconds(30))

        let report = await wipe.wipe.resume()

        #expect(isWithdrawal(report.failures.first, failingWith: .withdrawalUnfinished))
        #expect(fixture.lineRequests.count == 4)
        let lastEntries = try #require(fixture.lineRequests.last).fields["entries"]
        #expect(lastEntries == .array([]))
        #expect(fixture.relay.received.count == 4)
    }

    @Test func aRelayStartingAfreshAsItTakesTheReleasesLeavesTheWipePending() async throws {
        // The relay takes the withdrawal, starts afresh, and takes the lines released while saying so: no line is
        // left to send, but the fresh relay holds no withdrawal, which then can't reach it.
        let fixture = PushPassBookFixture(replies: [
            .answer("ok", fields: ["gen": .string("g1")]),
            .answer("ok"),
            .answer("ok", fields: ["gen": .string("g2")]),
            .response(.failure(.cannotConnectToHost))
        ])
        await fixture.giveTokens()
        let revoked = try await audiences(1, on: fixture)
        await fixture.book.revoke(revoked[0])
        fixture.advance(days: 2)
        let wipe = Wipe(fixture)

        let report = await spacing(fixture, times: 2) { await wipe.wipe.run() }

        #expect(isWithdrawal(report.failures.first, failingWith: .withdrawalUnfinished))
        #expect(wipe.wipe.isPending)
        #expect(wipe.erasedCount == 0)
    }
}
