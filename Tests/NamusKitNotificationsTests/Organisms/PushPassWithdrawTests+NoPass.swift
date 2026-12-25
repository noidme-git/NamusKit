import Foundation
import NamusKitCore
import Testing
@testable import NamusKitNotifications

// No pass after a withdrawal begins: one made then would count on the relay, and nothing could revoke it once the
// wipe has erased the install key.

extension PushPassWithdrawTests {
    @Test func aBookThatWithdrewMakesNoPassAndKeepsNoTokens() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        let people = try await audiences(1, on: fixture)
        fixture.advance(days: 2)
        _ = await Wipe(fixture).wipe.run()
        let sent = fixture.relay.received.count

        await #expect(throws: NotificationError.withdrawn) {
            try await fixture.book.pass(for: people[0], classes: Self.calls)
        }
        await #expect(throws: NotificationError.withdrawn) {
            try await fixture.book.pass(for: PassAudience(), classes: Self.calls)
        }
        let renewed = await fixture.book.tokensChanged(alert: PushPassBookFixture.alertToken, voip: nil)

        #expect(renewed.isEmpty)
        #expect(fixture.relay.received.count == sent)
        await #expect(throws: NotificationError.noPushToken) {
            try await fixture.nextLaunch().pass(for: PassAudience(), classes: Self.calls)
        }
    }

    @Test func aBookMakesNoPassWhileItsWithdrawalWaits() async throws {
        let fixture = PushPassBookFixture(replies: [.response(.failure(.cannotConnectToHost))])
        await fixture.giveTokens()
        _ = try await audiences(1, on: fixture)
        _ = await Wipe(fixture).wipe.run()

        await #expect(throws: NotificationError.withdrawn) {
            try await fixture.book.pass(for: PassAudience(), classes: Self.calls)
        }
        fixture.advance(days: 60)
        #expect(await fixture.book.renewDue().isEmpty)
    }

    @Test func theNextLaunchsBookMakesNoPassWhileTheWipeIsPending() async throws {
        // The relay takes the withdrawal, then can't be reached for the line that denies the pass made just before it.
        let fixture = PushPassBookFixture(replies: [.answer("ok"), .response(.failure(.cannotConnectToHost))])
        await fixture.giveTokens()
        _ = try await audiences(1, on: fixture)
        let wipe = Wipe(fixture)
        _ = await spacing(fixture, times: 1) { await wipe.wipe.run() }
        try #require(wipe.wipe.isPending)
        let next = fixture.nextLaunch()

        await #expect(throws: NotificationError.withdrawn) {
            try await next.pass(for: PassAudience(), classes: Self.calls)
        }
        fixture.advance(days: 60)
        #expect(await next.renewDue().isEmpty)
        #expect(await next.tokensChanged(alert: PushPassBookFixture.alertToken, voip: nil).isEmpty)
    }

    @Test func theAppsNextBookMakesPassesAgain() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        _ = try await audiences(1, on: fixture)
        fixture.advance(days: 2)
        _ = await Wipe(fixture).wipe.run()
        let next = fixture.nextLaunch()

        _ = await next.tokensChanged(alert: PushPassBookFixture.alertToken, voip: PushPassBookFixture.voipToken)

        _ = try await next.pass(for: PassAudience(), classes: Self.calls)
    }
}
