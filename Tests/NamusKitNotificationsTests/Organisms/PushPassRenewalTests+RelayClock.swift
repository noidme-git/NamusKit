import Foundation
import Testing
@testable import NamusKitNotifications

// Passes are dated by the relay's clock, as the relay's answers give it: one dated more than a day ahead of it, made
// while the device's clock was fast, is made again, and the book asks the relay daily while it holds passes, so it
// learns that clock though no line ever goes.

extension PushPassRenewalTests {
    @Test func aPassIsDatedByTheRelaysClock() async throws {
        // The device's clock is two days fast, and the relay's first answer says so.
        let relayTime = ScriptedPushRelay.time - 2 * Self.day
        let fixture = PushPassBookFixture(replies: [.answer("clock")], relayClockAhead: -2 * Self.day)
        await fixture.giveTokens()
        _ = await fixture.client.send(operation: "hello")

        let pass = try await fixture.book.pass(for: Self.noJitter, classes: [Self.calls])

        let opened = try fixture.open(pass)
        #expect(opened.madeAt == relayTime)
        #expect(opened.softEnd == relayTime + 90 * Self.day)
        #expect(pass.softEndDate == Date(timeIntervalSince1970: TimeInterval(relayTime + 90 * Self.day)))
    }

    @Test(arguments: [(ahead: Int64(2 * 86_400), isDue: true), (ahead: Int64(12 * 3_600), isDue: false)])
    func aPassDatedMoreThanADayAheadOfTheRelaysClockIsDue(ahead: Int64, isDue: Bool) async throws {
        // Made while the device's clock was fast, before the relay said so.
        let fixture = try await makeFixture([Self.tenDays], replies: [.answer("clock")], relayClockAhead: -ahead)
        _ = await fixture.client.send(operation: "hello")

        let renewed = await fixture.book.renewDue()

        #expect(renewed.keys.contains(Self.tenDays) == isDue)
        if let pass = renewed[Self.tenDays] {
            #expect(try fixture.open(pass).madeAt == ScriptedPushRelay.time - ahead)
        }
    }

    @Test func aPassMadeByAClockDaysFastIsMadeAgainAtTheRelaysDateTheNextDay() async throws {
        // A fresh install on a device whose clock is three days fast, with no one revoked: no line goes, so the relay
        // has answered nothing when the pass is made.
        let fixture = try await makeFixture([Self.noJitter], relayClockAhead: -3 * Self.day)
        fixture.advance(days: 1)

        let renewed = await fixture.book.renewDue()

        #expect(fixture.relay.received.map { $0.fields["op"] } == [.string("hello")])
        let pass = try #require(renewed[Self.noJitter])
        #expect(try fixture.open(pass).madeAt == ScriptedPushRelay.time - 2 * Self.day)
    }

    @Test func theBookAsksTheRelayOnceADayWhileItHoldsPasses() async throws {
        let fixture = try await makeFixture([Self.noJitter])

        _ = await fixture.book.renewDue()
        fixture.clock.advance(by: .seconds(Self.day - 1))
        _ = await fixture.book.renewDue()
        let withinADay = fixture.relay.received.count
        fixture.clock.advance(by: .seconds(1))
        _ = await fixture.book.renewDue()

        #expect(withinADay == 1)
        #expect(fixture.relay.received.map { $0.fields["op"] } == [.string("hello"), .string("hello")])
    }
}
