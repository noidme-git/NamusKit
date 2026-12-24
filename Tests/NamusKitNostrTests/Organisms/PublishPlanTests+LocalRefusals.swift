import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import Testing

/// The events a pool doesn't send because a relay would refuse them, expired, too large or about to be too old, and
/// the relay information it reads to know.
extension PublishPlanTests {
    // MARK: Too old, expired and too large

    @Test func aRefusalForTheRelaysDatesIsARemakeNotARefusal() async throws {
        let harness = PlanHarness([relayURL])
        let sockets = try await harness.open()
        let event = try makeEvent()

        let result = try await publish(
            event, plan: PublishPlan(), in: harness, on: sockets,
            answers: [ok(event, "invalid: created_at is too old [dates.past]")]
        )

        #expect(result.verdict == .remake(.tooOld))
    }

    @Test func anExpiredEventIsRefusedLocallyAndNeverSent() async throws {
        let harness = PlanHarness([relayURL])
        let sockets = try await harness.open()
        let expired = try makeEvent(tags: [.expiration(fixedNow.addingTimeInterval(-60))])

        let result = await harness.pool.publish(expired, plan: PublishPlan())

        #expect(result.verdict == .refusedLocally(.expired))
        #expect(result.outcomes.isEmpty)
        try await expectNothingSent(on: sockets[0], before: makeEvent("next"), in: harness.pool)
    }

    @Test func anEventThatExpiresLaterIsSent() async throws {
        let harness = PlanHarness([relayURL])
        let sockets = try await harness.open()
        let event = try makeEvent(tags: [.expiration(fixedNow.addingTimeInterval(60))])

        let result = try await publish(
            event, plan: PublishPlan(), in: harness, on: sockets, answers: [ok(event, accepted: true)]
        )

        #expect(result.verdict == .accepted)
    }

    @Test func withNoPublishedLimitAMessageOf69632BytesIsTheLargestSent() async throws {
        let harness = PlanHarness([relayURL])
        let sockets = try await harness.open()
        let overhead = ClientMessage.event(try makeEvent("")).encoded().utf8.count
        let largest = try makeEvent(String(repeating: "a", count: 69_632 - overhead))
        let larger = try makeEvent(String(repeating: "b", count: 69_632 - overhead + 1))
        #expect(ClientMessage.event(largest).encoded().utf8.count == 69_632)

        let refused = await harness.pool.publish(larger, plan: PublishPlan())
        #expect(refused.verdict == .refusedLocally(.tooLarge))
        #expect(refused.outcomes.isEmpty)

        let sent = try await publish(
            largest, plan: PublishPlan(), in: harness, on: sockets, answers: [ok(largest, accepted: true)]
        )
        #expect(sent.verdict == .accepted)
    }

    @Test func aMessageLargerThanTheRelayPublishesIsRefusedLocally() async throws {
        let relay = try InformedRelay(#"{"limitation":{"max_message_length":1000}}"#)
        let harness = PlanHarness([relay.url], information: relay.fetcher)
        let sockets = try await harness.open()
        #expect(await harness.pool.information(for: relay.url)?.limits.maxMessageLength == 1000)

        let result = await harness.pool.publish(try makeEvent(String(repeating: "a", count: 1000)), plan: PublishPlan())

        #expect(result.verdict == .refusedLocally(.tooLarge))
        try await expectNothingSent(on: sockets[0], before: makeEvent("small"), in: harness.pool)
    }

    @Test func anEventNearTheOldestDateTheRelayPublishesIsMadeAgainBeforeItsSent() async throws {
        // A window of 15 minutes, so a margin of a quarter of it, 225 seconds: from 675 seconds old it's made again.
        let relay = try InformedRelay(#"{"limitation":{"created_at_lower_limit":900}}"#)
        let harness = PlanHarness([relay.url], information: relay.fetcher)
        let sockets = try await harness.open()
        _ = await harness.pool.information(for: relay.url)

        let old = await harness.pool.publish(try Self.event(agedSeconds: 700), plan: PublishPlan())
        #expect(old.verdict == .remake(.tooOld))
        #expect(old.outcomes.isEmpty)

        let recent = try Self.event(agedSeconds: 600)
        let sent = try await publish(
            recent, plan: PublishPlan(), in: harness, on: sockets, answers: [ok(recent, accepted: true)]
        )
        #expect(sent.verdict == .accepted)
    }

    /// What some relay software publishes about itself: four fields, and no dates.
    static let fourFieldsOnly = #"{"limitation":{"max_message_length":131072,"max_subscriptions":20,"max_limit":500}}"#

    /// A day, in seconds.
    static let day: TimeInterval = 24 * 60 * 60

    @Test func anEventOfAnyAgeGoesToARelayThatPublishesNoWindow() async throws {
        let relay = try InformedRelay(Self.fourFieldsOnly)
        let harness = PlanHarness([relay.url], information: relay.fetcher)
        let sockets = try await harness.open()
        #expect(await harness.pool.information(for: relay.url)?.limits.maxMessageLength == 131_072)
        let old = try Self.event(agedSeconds: 5 * Self.day)

        let result = try await publish(
            old, plan: PublishPlan(), in: harness, on: sockets, answers: [ok(old, accepted: true)]
        )

        #expect(result.verdict == .accepted)
    }

    @Test func theWindowAnAppAssumesJudgesAnEventForARelayThatPublishesNone() async throws {
        // A window of 3 days, so a margin of an hour: from 71 hours old an event is made again.
        let assumed = RelayPool.Configuration(assumedOldestAccepted: .seconds(3 * Self.day))
        let relay = try InformedRelay(Self.fourFieldsOnly)
        let harness = PlanHarness([relay.url], information: relay.fetcher, configuration: assumed)
        let sockets = try await harness.open()
        _ = await harness.pool.information(for: relay.url)
        let hour: TimeInterval = 60 * 60

        let old = await harness.pool.publish(try Self.event(agedSeconds: 71 * hour), plan: PublishPlan())
        #expect(old.verdict == .remake(.tooOld))
        #expect(old.outcomes.isEmpty)

        let recent = try Self.event(agedSeconds: 71 * hour - 1)
        let sent = try await publish(
            recent, plan: PublishPlan(), in: harness, on: sockets, answers: [ok(recent, accepted: true)]
        )
        #expect(sent.verdict == .accepted)
    }

    @Test func aWindowTheRelayPublishesWinsOverTheOneAnAppAssumes() async throws {
        let assumed = RelayPool.Configuration(assumedOldestAccepted: .seconds(3 * Self.day))
        let relay = try InformedRelay(#"{"limitation":{"created_at_lower_limit":604800}}"#)
        let harness = PlanHarness([relay.url], information: relay.fetcher, configuration: assumed)
        let sockets = try await harness.open()
        #expect(await harness.pool.information(for: relay.url)?.limits.oldestAccepted == .seconds(604_800))
        let old = try Self.event(agedSeconds: 5 * Self.day)

        let result = try await publish(
            old, plan: PublishPlan(), in: harness, on: sockets, answers: [ok(old, accepted: true)]
        )

        #expect(result.verdict == .accepted)
    }

    @Test func theRelaysClockDecidesHowOldAnEventIs() async throws {
        // The relay's clock is 10 minutes ahead: an event the device dated 2 minutes ago is 12 minutes old to it.
        let relay = try InformedRelay(#"{"limitation":{"created_at_lower_limit":900}}"#, ahead: 600)
        let harness = PlanHarness([relay.url], information: relay.fetcher)
        _ = try await harness.open()
        #expect(await harness.pool.information(for: relay.url)?.clockOffset == .seconds(600))

        let result = await harness.pool.publish(try Self.event(agedSeconds: 120), plan: PublishPlan())

        #expect(result.verdict == .remake(.tooOld))
    }

    @Test func aLocalRefusalAtOneRelayLeavesTheOthersWhenAnyOneIsEnough() async throws {
        let relay = try InformedRelay(#"{"limitation":{"max_message_length":1000}}"#)
        let harness = PlanHarness([relay.url, relayURL], information: relay.fetcher)
        let sockets = try await harness.open()
        _ = await harness.pool.information(for: relay.url)
        let event = try makeEvent(String(repeating: "a", count: 1000))

        let publishing = Task { await harness.pool.publish(event, plan: PublishPlan()) }
        #expect(try await sockets[1].nextClientMessage() == .event(event))
        sockets[1].acknowledge(event)
        let result = await publishing.value

        #expect(result.verdict == .accepted)
        #expect(Set(result.outcomes.keys) == [relayURL])
    }

    // MARK: Relay information

    @Test func aStartingPoolReadsEachRelaysInformation() async throws {
        let relay = try InformedRelay("{}")
        let harness = PlanHarness([relay.url], information: relay.fetcher)
        await harness.pool.start()

        let requests = await relay.server.waitForRequests(count: 1)
        #expect(requests.count == 1)
    }

    @Test func aPoolWithoutAFetcherKnowsNoRelaysInformation() async {
        let harness = PlanHarness([relayURL])
        #expect(await harness.pool.information(for: relayURL) == nil)
    }

    @Test func aPoolKnowsNoInformationOfARelayItDoesntHave() async throws {
        let relay = try InformedRelay("{}")
        let harness = PlanHarness([relay.url], information: relay.fetcher)
        #expect(await harness.pool.information(for: relayURL) == nil)
        #expect(relay.server.requests.isEmpty)
    }
}
