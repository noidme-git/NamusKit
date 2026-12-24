import Foundation
import NamusKitCore
import Testing
@testable import NamusKitNotifications

// What the book saved, in a data wipe: its erase step removes it however the withdrawal ended, and until then a book
// of a later launch makes no pass. Once erased, the book saves and sends nothing more.

extension PushPassWithdrawTests {
    /// The key the fixture's book saves under.
    static let storeKey = "notifications.push-passes"

    /// A server the wipe can't reach, as another withdraw step meets it.
    struct ServerUnreachable: Error {}

    @Test func aWipeErasesTheTokensOfABookThatNeverMadeAPass() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()

        let report = await Wipe(fixture).wipe.run()

        #expect(report.isComplete)
        #expect(fixture.store.load(Self.storeKey) == nil)
        await #expect(throws: NotificationError.noPushToken) {
            try await fixture.nextLaunch().pass(for: PassAudience(), classes: Self.calls)
        }
    }

    @Test func erasingAnywayErasesWhatTheBookSaved() async throws {
        let fixture = PushPassBookFixture(replies: [.response(.failure(.cannotConnectToHost))])
        await fixture.giveTokens()
        _ = try await audiences(1, on: fixture)

        let report = await Wipe(fixture).wipe.run(withdrawing: .skipFailed)

        #expect(report.isComplete)
        #expect(fixture.store.load(Self.storeKey) == nil)
        await #expect(throws: NotificationError.noPushToken) {
            try await fixture.nextLaunch().pass(for: PassAudience(), classes: Self.calls)
        }
    }

    @Test func theNextLaunchsBookMakesNoPassWhileAnotherWithdrawalHoldsTheWipe() async throws {
        // The book's withdrawal finishes and another server's fails, so the wipe erases nothing and stays pending.
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        _ = try await audiences(1, on: fixture)
        fixture.advance(days: 2)
        let elsewhere = DataWipe.Step("elsewhere", phase: .withdraw) { throw ServerUnreachable() }
        let wipe = Wipe(fixture, alongside: [elsewhere])
        _ = await wipe.wipe.run()
        try #require(wipe.wipe.isPending)
        let next = fixture.nextLaunch()

        let renewed = await next.tokensChanged(
            alert: PushPassBookFixture.alertToken,
            voip: PushPassBookFixture.voipToken
        )

        #expect(renewed.isEmpty)
        await #expect(throws: NotificationError.withdrawn) {
            try await next.pass(for: PassAudience(), classes: Self.calls)
        }
    }

    @Test func aBookItsWipeErasedSavesAndSendsNothingAgain() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        _ = try await audiences(1, on: fixture)
        fixture.advance(days: 2)
        _ = await Wipe(fixture).wipe.run()
        let sent = fixture.relay.received.count
        fixture.clock.advance(by: .seconds(5))

        await fixture.book.revoke(PassAudience())

        #expect(fixture.store.load(Self.storeKey) == nil)
        #expect(fixture.relay.received.count == sent)
    }

    @Test func aSecondWipeInOneLaunchFindsNothingToWithdraw() async throws {
        let fixture = PushPassBookFixture()
        await fixture.giveTokens()
        _ = try await audiences(1, on: fixture)
        fixture.advance(days: 2)
        _ = await Wipe(fixture).wipe.run()
        let sent = fixture.relay.received.count
        fixture.clock.advance(by: .seconds(5))

        let again = await Wipe(fixture).wipe.run()

        #expect(again.isComplete)
        #expect(fixture.relay.received.count == sent)
    }
}
