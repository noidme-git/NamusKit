import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitSafety

// MARK: - The next launch, and a data wipe

extension SOSTests {
    @Test func anSOSThatsOnIsPickedUpAtTheNextLaunchSendsWhereThePersonIsAndCanBeStopped() async throws {
        var first: SOS? = makeSOS(store: store)
        try await startAndCountDown(try #require(first), alerting: [.sam], at: here)
        #expect(await eventually { first?.state.incident?.deliveries.first?.status.isDelivered == true })
        let incident = try #require(first?.state.incident)
        first = nil

        // By the next launch the person has moved: where they are now goes at once.
        clock.advance(by: .seconds(300))
        let moved = sampleLocation(at: clock.date, latitude: 48.86)
        source.report(moved)
        let second = makeSOS(store: store)
        #expect(second.state.incident?.id == incident.id)
        #expect(second.state.isOn)
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .locationUpdate] })
        #expect(sender.alerts(deliveredTo: .sam)[1].location == moved)

        second.stop()
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .locationUpdate, .allClear] })
        #expect(await eventually { store.load("safety.sos") == nil })
    }

    @Test func alertsStillOnTheirWayGoAgainAtTheNextLaunch() async throws {
        sender.failAlways(.ana)
        var first: SOS? = makeSOS(store: store)
        try await startAndCountDown(try #require(first), alerting: [.sam, .ana], at: here)
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos] && sender.attemptCount(for: .ana) == 1 })
        first = nil

        // The device's last location is old by the next launch, so only what was on its way goes.
        clock.advance(by: .seconds(300))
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
        let sos = makeSOS(store: store)
        try await startAndCountDown(sos, alerting: [.sam], at: here)
        #expect(await eventually { store.load("safety.sos") != nil })
        sos.stop()
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .allClear] })
        #expect(await eventually { store.load("safety.sos") == nil })
        #expect(makeSOS(store: store).state == .idle)
    }

    @Test func aDataWipeForgetsTheSOSWithoutSendingTheAllClear() async throws {
        sender.failAlways(.ana)
        let sos = makeSOS(store: store)
        try await startAndCountDown(sos, alerting: [.sam, .ana], at: here)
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
        #expect(source.locationWatcherCount == 0)
    }
}
