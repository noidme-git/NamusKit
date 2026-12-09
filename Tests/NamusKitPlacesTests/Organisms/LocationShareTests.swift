import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitPlaces

@Suite("Live location sharing: pacing and ending", .timeLimit(.minutes(1)))
struct LocationShareTests {
    // MARK: Pacing

    @Test("A move of more than 25 m goes once 30 s have passed; a smaller one doesn't")
    func moves() async throws {
        let harness = ShareHarness()
        try await harness.start()
        await harness.advance(by: .seconds(31))
        harness.source.report(harness.here(north: 10))
        harness.source.report(harness.here(north: 100))

        await harness.sender.waitForUpdates(count: 2)
        await harness.source.waitUntilHandled()
        #expect(harness.sender.locations.map(\.coordinate) == [Places.station, Places.station.moved(north: 100)])
        #expect(harness.sender.updates.map(\.sequence) == [0, 1])
        #expect(harness.sender.updates.last?.date == harness.date(after: .seconds(31)))
    }

    @Test("A move within 30 s waits for them, and then only the latest location goes")
    func heldMove() async throws {
        let harness = ShareHarness()
        try await harness.start()
        await harness.advance(by: .seconds(10))
        harness.source.report(harness.here(north: 100))
        harness.source.report(harness.here(north: 200))
        await harness.source.waitUntilHandled()
        #expect(harness.sender.updates.count == 1)

        await harness.clock.waitForSleepers(count: 2)
        harness.clock.advance(by: .seconds(20))
        await harness.sender.waitForUpdates(count: 2)
        #expect(harness.sender.locations.last?.coordinate == Places.station.moved(north: 200))
        #expect(harness.sender.updates.last?.date == harness.date(after: .seconds(30)))
    }

    @Test("A held move is dropped when the person comes back before it goes")
    func heldMoveDropped() async throws {
        let harness = ShareHarness()
        try await harness.start()
        await harness.advance(by: .seconds(10))
        harness.source.report(harness.here(north: 100))
        harness.source.report(harness.here(north: 5))
        await harness.source.waitUntilHandled()

        await harness.clock.waitForSleepers(count: 2)
        harness.clock.advance(by: .seconds(290))
        await harness.sender.waitForUpdates(count: 2)
        // The heartbeat at 5 minutes is the next update, with the latest location; nothing went at 30 s.
        #expect(harness.sender.updates.count == 2)
        #expect(harness.sender.updates.last?.date == harness.date(after: .seconds(300)))
        #expect(harness.sender.locations.last?.coordinate == Places.station.moved(north: 5))
    }

    @Test("When the person stays still, the location goes again every 5 minutes")
    func heartbeat() async throws {
        let harness = ShareHarness()
        let first = harness.here()
        try await harness.start(at: first)

        await harness.advance(by: .seconds(300))
        await harness.sender.waitForUpdates(count: 2)
        await harness.clock.waitForSleepers(count: 2)
        harness.clock.advance(by: .seconds(300))
        await harness.sender.waitForUpdates(count: 3)

        let updates = harness.sender.updates
        #expect(updates.map(\.sequence) == [0, 1, 2])
        #expect(harness.sender.locations == [first, first, first])
        #expect(updates.map(\.date) == [0, 300, 600].map { harness.date(after: .seconds($0)) })
    }

    @Test("Locations older than 2 minutes are left out while sharing")
    func staleWhileSharing() async throws {
        let harness = ShareHarness()
        try await harness.start()
        await harness.advance(by: .seconds(200))
        harness.source.report(location(Places.station.moved(north: 500), at: testStartDate))
        harness.source.report(harness.here(north: 50))
        await harness.sender.waitForUpdates(count: 2)
        #expect(harness.sender.locations.last?.coordinate == Places.station.moved(north: 50))
        #expect(harness.sender.updates.count == 2)
    }

    @Test("A coarse share sends nothing new while the person moves within their cell")
    func coarseShareStaysPut() async throws {
        let harness = ShareHarness(precision: .district)
        try await harness.start()
        await harness.advance(by: .seconds(31))
        harness.source.report(harness.here(north: 300))
        harness.source.report(harness.here(north: -300))
        await harness.source.waitUntilHandled()
        #expect(harness.sender.updates.count == 1)
    }

    @Test("Updates go one at a time, in order: the end waits for the update before it")
    func oneAtATime() async throws {
        let clock = ManualClock(startDate: testStartDate)
        let source = ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.whileInUse)))
        let sender = GatedSender()
        let share = LocationShare(
            duration: .seconds(3_600),
            precision: .exact,
            source: source,
            sender: sender,
            clock: clock,
            now: { clock.date }
        )
        source.report(location(Places.station, at: clock.date))
        let starting = Task { try await share.start() }
        await sender.waitForStarts(count: 1)
        sender.releaseOne()
        try await starting.value

        await clock.waitForSleepers(count: 2)
        clock.advance(by: .seconds(31))
        source.report(location(Places.station.moved(north: 100), at: clock.date))
        await sender.waitForStarts(count: 2)
        let stopping = Task { await share.stop() }
        for await state in await share.stateUpdates() where state == .ended(.stopped) {
            break
        }
        #expect(sender.started == [0, 1])

        sender.releaseOne()
        await sender.waitForStarts(count: 3)
        #expect(sender.started == [0, 1, 2])
        #expect(sender.finished == [0, 1])
        sender.releaseOne()
        await stopping.value
        #expect(sender.finished == [0, 1, 2])
    }

    @Test("A failed update is logged and the share goes on")
    func failedUpdate() async throws {
        let harness = ShareHarness()
        try await harness.start()
        harness.sender.isFailing = true
        await harness.advance(by: .seconds(31))
        harness.source.report(harness.here(north: 100))
        await harness.sender.waitForUpdates(count: 2)

        harness.sender.isFailing = false
        await harness.advance(by: .seconds(31))
        harness.source.report(harness.here(north: 200))
        await harness.sender.waitForUpdates(count: 3)
        #expect(harness.sender.updates.map(\.sequence) == [0, 1, 2])
        #expect(await harness.share.state == .sharing)
    }

    // MARK: Ending

    @Test("When its time runs out, the share sends its end and stops following the location")
    func expires() async throws {
        let harness = ShareHarness(duration: .seconds(240))
        try await harness.start()
        await harness.advance(by: .seconds(240))
        await harness.sender.waitForUpdates(count: 2)

        #expect(harness.sender.updates.last == LocationShare.Update(
            sequence: 1,
            content: .ended(.expired),
            endDate: harness.date(after: .seconds(240)),
            date: harness.date(after: .seconds(240))
        ))
        #expect(await harness.share.state == .ended(.expired))
        await harness.source.waitForLocationWatchers(count: 0)
        #expect(harness.clock.sleeperCount == 0)
    }

    @Test("Stopping sends the end, returns once it has gone, and nothing goes after it")
    func stops() async throws {
        let harness = ShareHarness()
        try await harness.start()
        await harness.share.stop()

        #expect(harness.sender.updates.map(\.content) == [.location(harness.here()), .ended(.stopped)])
        #expect(await harness.share.state == .ended(.stopped))
        await harness.source.waitForLocationWatchers(count: 0)
        #expect(harness.clock.sleeperCount == 0)
        harness.clock.advance(by: .seconds(4_000))
        #expect(harness.sender.updates.count == 2)

        await harness.share.stop()
        #expect(harness.sender.updates.count == 2)
    }

    @Test("When the person stops letting the app have their location, the share ends and says why")
    func authorizationRevoked() async throws {
        let harness = ShareHarness()
        try await harness.start()
        harness.source.setAuthorization(LocationAuthorization(access: .denied))
        await harness.sender.waitForUpdates(count: 2)
        #expect(harness.sender.updates.last?.content == .ended(.authorizationRevoked))
        #expect(await harness.share.state == .ended(.authorizationRevoked))
    }

    @Test("When the person turns Precise Location off, the share goes on")
    func reducedAccuracy() async throws {
        let harness = ShareHarness()
        try await harness.start()
        harness.source.setAuthorization(LocationAuthorization(access: .granted(.whileInUse), accuracy: .reduced))
        await harness.source.waitUntilHandled()
        #expect(await harness.share.state == .sharing)
        #expect(harness.sender.updates.count == 1)
    }

    @Test("When the system stops giving locations, the share ends and says why")
    func sourceEnds() async throws {
        let harness = ShareHarness()
        try await harness.start()
        harness.source.finishLocationUpdates()
        await harness.sender.waitForUpdates(count: 2)
        #expect(harness.sender.updates.last?.content == .ended(.locationUnavailable))
        #expect(await harness.share.state == .ended(.locationUnavailable))
    }

    @Test("The state stream gives the present state and each change, and ends with the share")
    func states() async throws {
        let harness = ShareHarness()
        let states = await harness.share.stateUpdates()
        let collected = Task {
            var all: [LocationShare.State] = []
            for await state in states {
                all.append(state)
            }
            return all
        }
        try await harness.start()
        await harness.share.stop()
        #expect(await collected.value == [.ready, .starting, .sharing, .ended(.stopped)])

        var afterward: [LocationShare.State] = []
        for await state in await harness.share.stateUpdates() {
            afterward.append(state)
        }
        #expect(afterward == [.ended(.stopped)])
    }
}
