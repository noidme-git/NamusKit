import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitWire
import Testing
@testable import NamusKitNotifications

/// When the pass book makes passes again, on its clock: from 40 days, each audience on a day of its own and every one
/// by 50, past a soft end, after the relay moves to its next key and when the device's tokens change; and the lines it
/// sends again before the relay would drop them.
@Suite("Push pass renewal", .timeLimit(.minutes(1)))
struct PushPassRenewalTests {
    static let calls = PushClasses(rawValue: 1)
    static let day = PushPassBookFixture.day
    /// Audiences that wait no jitter, five days of it, and all ten days of it.
    static let noJitter = PushPassBookFixture.audience(0)
    static let fiveDays = PushPassBookFixture.audience(5 * 86_400)
    static let tenDays = PushPassBookFixture.audience(10 * 86_400)

    /// A book with the device's tokens and a pass made for each audience, at the clock's start.
    func makeFixture(
        _ audiences: [PassAudience] = [noJitter, fiveDays, tenDays],
        keyIDs: [UInt8] = [1],
        replies: [ScriptedPushRelay.Reply] = [],
        policy: PassPolicy = PassPolicy()
    ) async throws -> PushPassBookFixture {
        let fixture = PushPassBookFixture(keyIDs: keyIDs, replies: replies, policy: policy)
        await fixture.giveTokens()
        for audience in audiences {
            _ = try await fixture.book.pass(for: audience, classes: [Self.calls])
        }
        return fixture
    }

    // MARK: Age

    @Test func noPassIsDueBefore40Days() async throws {
        let fixture = try await makeFixture()

        fixture.clock.advance(by: .seconds(40 * Self.day - 1))
        let renewed = await fixture.book.renewDue()

        #expect(renewed.isEmpty)
    }

    @Test func at40DaysOnlyAnAudienceThatWaitsNoJitterIsDue() async throws {
        let fixture = try await makeFixture()

        fixture.advance(days: 40)
        let renewed = await fixture.book.renewDue()

        #expect(Set(renewed.keys) == [Self.noJitter])
    }

    @Test func eachAudienceWaitsItsOwnPartOfTheJitterAndEveryOneIsDueBy50Days() async throws {
        let fixture = try await makeFixture()

        fixture.advance(days: 45)
        let at45 = await fixture.book.renewDue()
        fixture.advance(days: 5)
        let at50 = await fixture.book.renewDue()

        #expect(Set(at45.keys) == [Self.noJitter, Self.fiveDays])
        #expect(Set(at50.keys) == [Self.tenDays])
    }

    @Test func aPassMadeAgainIsDatedAnewKeepsItsClassesAndIsGivenFromThen() async throws {
        let fixture = try await makeFixture([Self.noJitter])
        let before = try await fixture.book.pass(for: Self.noJitter, classes: [Self.calls])

        fixture.advance(days: 40)
        let renewals = await fixture.book.renewDue()
        let renewed = try #require(renewals[Self.noJitter])
        let given = try await fixture.book.pass(for: Self.noJitter, classes: [Self.calls])

        let opened = try fixture.open(renewed)
        #expect(renewed != before)
        #expect(given == renewed)
        #expect(opened.madeAt == fixture.time)
        #expect(opened.softEnd == fixture.time + 90 * Self.day)
        #expect(opened.classes == 1)
        #expect(renewed.softEndDate == Date(timeIntervalSince1970: TimeInterval(fixture.time + 90 * Self.day)))
        let next = await fixture.book.renewDue()
        #expect(next.isEmpty)
    }

    // MARK: Soft end

    @Test func at90DaysAPassPastItsSoftEndIsMadeAgain() async throws {
        let fixture = try await makeFixture([Self.tenDays])

        fixture.advance(days: 90)
        let given = try await fixture.book.pass(for: Self.tenDays, classes: [Self.calls])

        let opened = try fixture.open(given)
        #expect(opened.madeAt == fixture.time)
        #expect(given.softEndDate == Date(timeIntervalSince1970: TimeInterval(fixture.time + 90 * Self.day)))
    }

    @Test func aPassPastItsSoftEndIsDueEvenBeforeItsRenewalAge() async throws {
        let policy = PassPolicy(softLife: .seconds(30 * Self.day), renewJitter: .zero)
        let fixture = try await makeFixture([Self.tenDays], policy: policy)

        fixture.clock.advance(by: .seconds(30 * Self.day - 1))
        let early = await fixture.book.renewDue()
        fixture.clock.advance(by: .seconds(1))
        let renewed = await fixture.book.renewDue()

        #expect(early.isEmpty)
        #expect(Set(renewed.keys) == [Self.tenDays])
    }

    // MARK: Tokens

    @Test func aTokenChangeSealsEveryPassAgainWithTheNewTokens() async throws {
        let fixture = try await makeFixture([Self.noJitter, Self.tenDays])
        let newAlert = String(repeating: "c1", count: 32)

        let renewed = await fixture.book.tokensChanged(alert: newAlert, voip: PushPassBookFixture.voipToken)

        #expect(Set(renewed.keys) == [Self.noJitter, Self.tenDays])
        for pass in renewed.values {
            let opened = try fixture.open(pass)
            #expect(opened.alertToken == Data(repeating: 0xC1, count: 32))
            #expect(opened.voipToken == Data(repeating: 0xB0, count: 32))
        }
        let given = try await fixture.nextLaunch().pass(for: Self.tenDays, classes: [Self.calls])
        #expect(given == renewed[Self.tenDays])
        #expect(fixture.relay.received.isEmpty)
    }

    @Test func theSameTokensMakeNothingAgain() async throws {
        let fixture = try await makeFixture()

        let renewed = await fixture.giveTokens()

        #expect(renewed.isEmpty)
    }

    @Test func aPassThatCantBeMadeAgainStaysDueUntilItCan() async throws {
        let fixture = try await makeFixture([Self.noJitter, Self.tenDays])

        let withoutTokens = await fixture.book.tokensChanged(alert: nil, voip: nil)
        let stillWithout = await fixture.book.renewDue()
        let withTokens = await fixture.giveTokens()

        #expect(withoutTokens.isEmpty)
        #expect(stillWithout.isEmpty)
        #expect(Set(withTokens.keys) == [Self.noJitter, Self.tenDays])
    }

    // MARK: The relay's key

    @Test func aRekeyMakesEveryPassAgainSealedToTheNextKey() async throws {
        let fixture = try await makeFixture([Self.noJitter, Self.tenDays], keyIDs: [1, 2], replies: [.answer("rekey")])

        _ = await fixture.client.send(operation: "hello")
        let renewed = await fixture.book.renewDue()

        #expect(fixture.client.sealingKey.id == 2)
        #expect(Set(renewed.keys) == [Self.noJitter, Self.tenDays])
        for pass in renewed.values {
            #expect(pass.sealed.first == 2)
            #expect(try fixture.open(pass).keyID == 2)
        }
        let again = await fixture.book.renewDue()
        #expect(again.isEmpty)
    }

    // MARK: The relay's clock

    @Test func aPassIsDatedByTheRelaysClock() async throws {
        // The device's clock is two days fast, and the relay's first answer says so.
        let relayTime = ScriptedPushRelay.time - 2 * Self.day
        let fixture = PushPassBookFixture(replies: [.answer("clock", time: relayTime)])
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
        let fixture = try await makeFixture([Self.tenDays], replies: [
            .answer("clock", time: ScriptedPushRelay.time - ahead)
        ])
        _ = await fixture.client.send(operation: "hello")

        let renewed = await fixture.book.renewDue()

        #expect(renewed.keys.contains(Self.tenDays) == isDue)
        if let pass = renewed[Self.tenDays] {
            #expect(try fixture.open(pass).madeAt == ScriptedPushRelay.time - ahead)
        }
    }

    // MARK: Lines

    @Test func at339DaysALineGoesAgainSoTheRelayKeepsItPast399Days() async throws {
        let fixture = try await makeFixture([Self.noJitter])
        await fixture.book.revoke(Self.noJitter)
        let first = try #require(fixture.lineRequests.only)
        let firstUntil = try #require(first.timestamp) + 399 * Self.day

        fixture.advance(days: 338)
        _ = await fixture.book.renewDue()
        #expect(fixture.lineRequests.count == 1)

        fixture.advance(days: 1)
        _ = await fixture.book.renewDue()
        let resent = try #require(fixture.lineRequests.last)
        let entry = try #require(PushPassBookFixture.entries(of: resent).only)
        let until = try #require(resent.timestamp) + 399 * Self.day
        #expect(fixture.lineRequests.count == 2)
        #expect(entry["k"] == PushPassBookFixture.entries(of: first).only?["k"])
        #expect(entry["until"] == .number(Double(until)))
        #expect(until > firstUntil)

        fixture.advance(days: 60)
        _ = await fixture.book.renewDue()
        #expect(fixture.lineRequests.count == 2)
    }

    @Test func aRefreshTheRelayRefusesWaitsForTheRelayToStartAfresh() async throws {
        let fixture = try await makeFixture([Self.noJitter], replies: [.answer("ok"), .answer("bad")])
        await fixture.book.revoke(Self.noJitter)

        fixture.advance(days: 339)
        _ = await fixture.book.renewDue()

        #expect(fixture.lineRequests.count == 2)
        #expect(fixture.clock.sleeperCount == 0)
        fixture.advance(days: 1)
        _ = await fixture.book.renewDue()
        #expect(fixture.lineRequests.count == 2)
    }

    @Test func aLineSettlesOnceEveryPassMadeBeforeTheRevokeHasLapsed() async throws {
        let fixture = try await makeFixture([Self.noJitter])
        await fixture.book.revoke(Self.noJitter)
        fixture.advance(days: 339)
        _ = await fixture.book.renewDue()
        let refreshed = fixture.relay.received.count

        // Past 400 days no pass made before the revoke wakes the device: the line is neither refreshed nor asked
        // after, and its audience is still never given a pass.
        fixture.advance(days: 62)
        _ = await fixture.book.renewDue()
        fixture.advance(days: 279)
        _ = await fixture.book.renewDue()

        #expect(refreshed == 2)
        #expect(fixture.relay.received.count == 2)
        await #expect(throws: NotificationError.audienceRevoked) {
            try await fixture.book.pass(for: Self.noJitter, classes: [Self.calls])
        }
    }

    @Test func aLineMattersUntilItsAudiencesLastPassHasLapsedThoughItWasDatedAheadOfTheRevoke() async throws {
        // The pass is made while the device's clock is two days fast; the relay says so before the revoke.
        let fixture = try await makeFixture([Self.tenDays], replies: [
            .answer("clock", time: ScriptedPushRelay.time - 2 * Self.day)
        ])
        _ = await fixture.client.send(operation: "hello")
        await fixture.book.revoke(Self.tenDays)
        fixture.advance(days: 339)
        _ = await fixture.book.renewDue()

        // 399 days by the relay's clock after the pass's date, it may still wake the device.
        fixture.advance(days: 62)
        let beforeLapse = fixture.relay.received.count
        _ = await fixture.book.renewDue()
        let asked = fixture.relay.received.count - beforeLapse
        fixture.advance(days: 2)
        _ = await fixture.book.renewDue()

        #expect(asked == 1)
        #expect(fixture.relay.received.count == beforeLapse + 1)
    }

    // MARK: The relay starting afresh

    @Test func aRelayThatStartedAfreshGetsOnlyTheLinesThatStillMatter() async throws {
        let fixture = try await makeFixture([Self.noJitter, Self.fiveDays], replies: [
            .answer("ok", fields: ["gen": .string("g1")]),
            .answer("ok", fields: ["gen": .string("g1")]),
            .answer("ok", fields: ["gen": .string("g2")])
        ])
        await fixture.book.revoke(Self.noJitter)
        fixture.advance(days: 339)
        _ = await fixture.book.renewDue()

        fixture.advance(days: 62)
        await fixture.book.revoke(Self.fiveDays)

        let installKey = try await fixture.installKey()
        let keys = [Self.noJitter, Self.fiveDays].map {
            JSONValue.string(PushPassBookFixture.entryKey(installKey: installKey, audience: $0))
        }
        let requests = fixture.lineRequests.map { PushPassBookFixture.entries(of: $0).compactMap { $0["k"] } }
        #expect(requests == [[keys[0]], [keys[0]], [keys[1]]])
    }

    @Test func aDayAfterTheRelayLastAnsweredTheBookAsksWhetherItStartedAfreshAndSendsTheLinesAgain() async throws {
        let fixture = try await makeFixture([Self.noJitter], replies: [
            .answer("ok", fields: ["gen": .string("g1")]),
            .answer("ok", fields: ["gen": .string("g2")]),
            .answer("ok", fields: ["gen": .string("g2")])
        ])
        await fixture.book.revoke(Self.noJitter)

        fixture.clock.advance(by: .seconds(Self.day - 1))
        _ = await fixture.book.renewDue()
        let withinADay = fixture.relay.received.count
        fixture.clock.advance(by: .seconds(1))
        _ = await fixture.book.renewDue()
        _ = await fixture.book.renewDue()

        #expect(withinADay == 1)
        let operations = fixture.relay.received.map { $0.fields["op"] }
        #expect(operations == [.string("set"), .string("hello"), .string("set")])
        let resent = try #require(fixture.lineRequests.last)
        #expect(PushPassBookFixture.entries(of: resent).count == 1)
    }
}

extension Array {
    /// The one element, or nil when there are none or several.
    fileprivate var only: Element? {
        count == 1 ? first : nil
    }
}
