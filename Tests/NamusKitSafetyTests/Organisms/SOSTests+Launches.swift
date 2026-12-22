import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitSafety

// MARK: - The next launch, and a data wipe

extension SOSTests {
    @Test func anSOSThatsOngoingIsPickedUpAtTheNextLaunchSendsWhereThePersonIsAndCanBeStopped() async throws {
        var first: SOS? = makeSOS(store: store)
        try await startAndCountDown(try #require(first), alerting: [.sam], at: here)
        #expect(await eventually { first?.state.incident?.deliveries.first?.status.isAccepted == true })
        let incident = try #require(first?.state.incident)
        first = nil

        // By the next launch the person has moved: where they are now goes at once.
        clock.advance(by: .seconds(300))
        let moved = sampleLocation(at: clock.date, latitude: 48.86)
        source.report(moved)
        let second = makeSOS(store: store)
        #expect(second.state.incident?.id == incident.id)
        #expect(second.state.isOngoing)
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .locationUpdate] })
        #expect(sender.alerts(deliveredTo: .sam)[1].location == moved)

        second.stop()
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .locationUpdate, .allClear] })
        #expect(await eventually { (try? store.load("sos")) == nil })
    }

    @Test func anSOSWaitingForALocationWhenTheAppStopsGoesAtOnceAtTheNextLaunch() async throws {
        var first: SOS? = makeSOS(store: store)
        try await startAndCountDown(try #require(first), alerting: [.sam])
        // The countdown has ended, and the SOS waits up to 5 more seconds for a location: it's kept as it waits.
        await clock.waitForSleepers(count: 2)
        #expect(await eventually { (try? store.load("sos")) != nil })
        first = nil
        await settle()
        #expect(sender.attempts.isEmpty)

        let second = makeSOS(store: store)
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos] })
        #expect(sender.delivered[0].alert.location == nil)
        #expect(await eventually { second.state.logName == "active" })
    }

    @Test func alertsStillOnTheirWayGoAgainAtTheNextLaunch() async throws {
        sender.failAlways(.ana)
        var first: SOS? = makeSOS(store: store)
        try await startAndCountDown(try #require(first), alerting: [.sam, .ana], at: here)
        #expect(await eventually { first?.state.incident?.deliveries.map(\.status.isRetrying) == [false, true] })
        #expect(first?.state.incident?.deliveries.first?.status.isAccepted == true)
        first = nil

        // The device's last location is old by the next launch, so only what was on its way goes.
        clock.advance(by: .seconds(300))
        let relaunched = FakeAlertSender()
        let second = makeSOS(store: store, sender: relaunched)
        #expect(await eventually { relaunched.kinds(deliveredTo: .ana) == [.sos] })
        #expect(relaunched.kinds(deliveredTo: .sam).isEmpty)
        #expect(await eventually { second.state.incident?.deliveries.allSatisfy(\.status.isAccepted) == true })
    }

    @Test func somethingUnreadableKeptIsForgotten() throws {
        try store.save(damagedFile("not an SOS"), to: "sos")
        let sos = makeSOS(store: store)
        #expect(sos.state == .idle)
        #expect(try store.load("sos") == nil)
    }

    @Test func whatCantBeReadNowStaysForALaterLaunch() async throws {
        var first: SOS? = makeSOS(store: store)
        try await startAndCountDown(try #require(first), alerting: [.sam], at: here)
        #expect(await eventually { sender.delivered.count == 1 })
        first = nil

        let locked = FaultInjectingFileStore(store)
        locked.fail([.load], with: CoreError.deviceLocked)
        #expect(makeSOS(store: locked).state == .idle)
        #expect(try store.load("sos") != nil)

        locked.stopFailing()
        #expect(makeSOS(store: locked).state.isOngoing)
    }

    @Test func anSOSKeptThatCantBeReadYetIsPickedUpAtReload() async throws {
        var first: SOS? = makeSOS(store: store)
        try await startAndCountDown(try #require(first), alerting: [.sam], at: here)
        #expect(await eventually { first?.state.incident?.deliveries.first?.status.isAccepted == true })
        let incident = try #require(first?.state.incident)
        first = nil

        let locked = FaultInjectingFileStore(store)
        locked.fail([.load], with: CoreError.deviceLocked)
        let early = makeSOS(store: locked)
        early.reload()
        #expect(early.state == .idle)

        // Unlocked: the same SOS shows it, and the person can say they're safe.
        locked.stopFailing()
        early.reload()
        #expect(early.state.incident?.id == incident.id)
        #expect(early.state.isOngoing)
        early.stop()
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .allClear] })
        #expect(await eventually { (try? store.load("sos")) == nil })
    }

    @Test func anSOSStartedBeforeTheKeptOneCanBeReadGoesWithoutReplacingIt() async throws {
        var first: SOS? = makeSOS(store: store)
        try await startAndCountDown(try #require(first), alerting: [.sam], at: here)
        #expect(await eventually { first?.state.incident?.deliveries.first?.status.isAccepted == true })
        let kept = try #require(first?.state.incident)
        first = nil
        let file = try store.load("sos")

        let locked = FaultInjectingFileStore(store)
        locked.fail([.load], with: CoreError.deviceLocked)
        let early = makeSOS(store: locked)
        try await startAndCountDown(early, alerting: [.ana], at: here)
        #expect(await eventually { sender.kinds(deliveredTo: .ana) == [.sos] })
        #expect(try store.load("sos") == file)

        // Readable now, but an SOS is under way: the one kept waits until it's over, and still isn't replaced.
        locked.stopFailing()
        early.reload()
        #expect(early.state.incident?.id != kept.id)
        #expect(try store.load("sos") == file)

        // Once its all-clear has gone, the SOS kept is picked up on its own, for the person to stop too.
        early.stop()
        #expect(await eventually { early.state.incident?.id == kept.id })
        #expect(sender.kinds(deliveredTo: .ana) == [.sos, .allClear])
        #expect(early.state.isOngoing)
    }

    @Test func nothingIsKeptOnceTheAllClearHasGone() async throws {
        let sos = makeSOS(store: store)
        try await startAndCountDown(sos, alerting: [.sam], at: here)
        #expect(await eventually { (try? store.load("sos")) != nil })
        sos.stop()
        // The SOS goes first, even if it hadn't been tried when the person stopped it.
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .allClear] })
        #expect(await eventually { (try? store.load("sos")) == nil })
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
        #expect(try store.load("sos") == nil)

        sender.recover(.ana)
        clock.advance(by: .seconds(600))
        await settle()
        #expect(sender.delivered.map(\.alert.kind) == [.sos])
        #expect(source.locationWatcherCount == 0)
    }

    @Test func aDataWipeThatCantRemoveWhatsKeptSaysSo() async throws {
        let files = FaultInjectingFileStore()
        let sos = makeSOS(store: files)
        try await startAndCountDown(sos, alerting: [.sam], at: here)
        #expect(await eventually { sender.delivered.count == 1 })

        files.fail([.remove], with: CoreError.permissionDenied)
        var registry = Registry()
        sos.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())
        let report = await wipe.run()
        #expect(report.isComplete == false)
        #expect(sos.state == .idle)
    }
}
