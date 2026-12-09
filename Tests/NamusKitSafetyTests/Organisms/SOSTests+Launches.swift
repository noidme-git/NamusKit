import Foundation
import NamusKitCore
import NamusKitNotifications
import NamusKitPlaces
import NamusKitTesting
import Testing
@testable import NamusKitSafety

// MARK: - The next launch, and a data wipe

extension SOSTests {
    @Test func anSOSThatsOnIsPickedUpAtTheNextLaunchAndCanBeStopped() async throws {
        locations.setInitialUpdates([.location(here)])
        var first: SOS? = makeSOS(store: store)
        try await startAndCountDown(try #require(first), alerting: [.sam])
        #expect(await eventually { first?.state.incident?.deliveries.first?.status.isDelivered == true })
        let incident = try #require(first?.state.incident)
        first = nil

        locations.setInitialUpdates([])
        let second = makeSOS(store: store)
        #expect(second.state.incident?.id == incident.id)
        #expect(second.state.isOn)
        second.stop()
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .allClear] })
        #expect(await eventually { store.load("safety.sos") == nil })
    }

    @Test func alertsStillOnTheirWayGoAgainAtTheNextLaunch() async throws {
        locations.setInitialUpdates([.location(here)])
        sender.failAlways(.ana)
        var first: SOS? = makeSOS(store: store)
        try await startAndCountDown(try #require(first), alerting: [.sam, .ana])
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos] && sender.attemptCount(for: .ana) == 1 })
        first = nil

        locations.setInitialUpdates([])
        let relaunched = FakeAlertSender()
        let second = makeSOS(store: store, sender: relaunched)
        #expect(await eventually { relaunched.kinds(deliveredTo: .ana) == [.sos] })
        #expect(relaunched.kinds(deliveredTo: .sam).isEmpty)
        #expect(await eventually { second.state.incident?.deliveries.allSatisfy(\.status.isDelivered) == true })
    }

    @Test func somethingUnreadableKeptIsForgotten() {
        store.save(Data("not an SOS".utf8), to: "safety.sos")
        let sos = makeSOS(store: store)
        #expect(sos.state == .idle)
        #expect(store.load("safety.sos") == nil)
    }

    @Test func nothingIsKeptOnceTheAllClearHasGone() async throws {
        locations.setInitialUpdates([.location(here)])
        let sos = makeSOS(store: store)
        try await startAndCountDown(sos, alerting: [.sam])
        #expect(await eventually { store.load("safety.sos") != nil })
        sos.stop()
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .allClear] })
        #expect(await eventually { store.load("safety.sos") == nil })
        #expect(makeSOS(store: store).state == .idle)
    }

    @Test func aDataWipeForgetsTheSOSWithoutSendingTheAllClear() async throws {
        locations.setInitialUpdates([.location(here)])
        sender.failAlways(.ana)
        let sos = makeSOS(store: store)
        try await startAndCountDown(sos, alerting: [.sam, .ana])
        #expect(await eventually { sender.delivered.count == 1 })

        var registry = Registry()
        sos.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())
        let report = await wipe.run()
        #expect(report.isComplete)
        #expect(sos.state == .idle)
        #expect(store.load("safety.sos") == nil)

        sender.recover(.ana)
        clock.advance(by: .seconds(600))
        await settle()
        #expect(sender.delivered.map(\.alert.kind) == [.sos])
        #expect(await eventually { locations.followerCount == 0 })
    }
}

// MARK: - Watching

extension SOSTests {
    @Test func updatesStartWithThePresentStateAndFollowEachChange() async throws {
        let sos = makeSOS()
        var states = sos.updates().makeAsyncIterator()
        #expect(await states.next() == .idle)

        try sos.start(alerting: [.sam])
        #expect(await states.next() == .countingDown(until: testStartDate.addingTimeInterval(5)))
        sos.cancel()
        #expect(await states.next() == .idle)
    }

    @Test func aPolicyChangeAppliesFromTheNextStart() async throws {
        locations.setInitialUpdates([.location(here)])
        let sos = makeSOS()
        sos.policy.countdown = .seconds(2)
        try sos.start(alerting: [.sam])
        #expect(sos.state == .countingDown(until: testStartDate.addingTimeInterval(2)))
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(2))
        #expect(await eventually { sender.delivered.count == 1 })
    }
}
