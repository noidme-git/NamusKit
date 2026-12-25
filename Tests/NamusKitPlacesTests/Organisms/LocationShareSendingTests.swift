import Foundation
import NamusKitTesting
import Synchronization
import Testing
@testable import NamusKitPlaces

@Suite("Live location sharing: a slow sender, stale tasks and an early end", .timeLimit(.minutes(1)))
struct LocationShareSendingTests {
    // MARK: While the first update is on its way

    @Test("Taking permission away while the first update is on its way ends the share, with an end after it")
    func revokedWhileTheFirstUpdateGoes() async throws {
        let gated = GatedShareHarness()
        gated.source.report(gated.here())
        let starting = Task { try await gated.share.start() }
        await gated.sender.waitForStarts(count: 1)
        gated.source.setAuthorization(LocationAuthorization(access: .denied))

        await #expect(throws: PlacesError.notAuthorized(.denied)) { try await starting.value }
        #expect(gated.share.state == .ended(.authorizationRevoked))
        gated.sender.releaseOne()
        await gated.sender.waitForStarts(count: 2)
        #expect(gated.sender.updates.map(\.content).last == .ended(.authorizationRevoked))
        gated.sender.releaseOne()
        await gated.source.waitForLocationWatchers(count: 0)
    }

    @Test("When the system stops giving locations while the first update is on its way, the share ends")
    func sourceEndsWhileTheFirstUpdateGoes() async throws {
        let gated = GatedShareHarness()
        gated.source.report(gated.here())
        let starting = Task { try await gated.share.start() }
        await gated.sender.waitForStarts(count: 1)
        gated.source.finishLocationUpdates()

        await #expect(throws: PlacesError.locationUnavailable) { try await starting.value }
        #expect(gated.share.state == .ended(.locationUnavailable))
        gated.sender.releaseOne()
        await gated.sender.waitForStarts(count: 2)
        #expect(gated.sender.started == [0, 1])
        gated.sender.releaseOne()
    }

    @Test("Stopping a share that has ended returns once its end, waiting to go or with the sender, has gone")
    func stopAfterItEnded() async throws {
        let gated = GatedShareHarness()
        gated.source.report(gated.here())
        let starting = Task { try await gated.share.start() }
        await gated.sender.waitForStarts(count: 1)
        gated.source.finishLocationUpdates()
        await #expect(throws: PlacesError.locationUnavailable) { try await starting.value }

        let hasStopped = Mutex(false)
        let stopping = Task {
            await gated.share.stop()
            hasStopped.withLock { $0 = true }
        }
        // The end waits behind the first update.
        await settle()
        #expect(hasStopped.withLock { $0 } == false)
        gated.sender.releaseOne()
        // Then it's with the sender.
        await gated.sender.waitForStarts(count: 2)
        await settle()
        #expect(hasStopped.withLock { $0 } == false)
        gated.sender.releaseOne()
        await stopping.value
        #expect(gated.sender.finished == [0, 1])
    }

    @Test("Stopping a share that has ended, its end still on its way, returns once the end has gone")
    func stopWhileTheEndGoes() async throws {
        let gated = GatedShareHarness()
        let (share, sender) = (gated.share, gated.sender)
        gated.source.report(gated.here())
        let starting = Task { try await share.start() }
        await sender.waitForStarts(count: 1)
        let stopping = Task { await share.stop() }
        await #expect(throws: PlacesError.cancelled) { try await starting.value }

        // The share has ended, its end waiting behind the first update: stopping it again waits for that end too.
        let again = Task { () -> [Int] in
            await share.stop()
            return sender.finished
        }
        await settle()
        sender.releaseOne()
        await sender.waitForStarts(count: 2)
        sender.releaseOne()
        #expect(await again.value == [0, 1])
        await stopping.value
    }

    @Test("A move that comes while the first update is on its way is weighed once the first has gone")
    func moveWhileTheFirstUpdateGoes() async throws {
        let gated = GatedShareHarness()
        gated.source.report(gated.here())
        let starting = Task { try await gated.share.start() }
        await gated.sender.waitForStarts(count: 1)
        gated.source.report(gated.here(north: 100))
        await gated.source.waitUntilHandled()
        gated.sender.releaseOne()
        try await starting.value

        // It moved far enough, but within the minimum interval of the first: it goes once that has passed.
        await gated.clock.waitForSleepers(count: 2)
        gated.clock.advance(by: .seconds(30))
        await gated.sender.waitForStarts(count: 2)
        #expect(gated.sender.updates.last?.content == .location(location(
            Places.station.moved(north: 100),
            at: testStartDate
        )))
        gated.sender.releaseOne()
    }

    // MARK: A slow sender

    @Test("While a move is on its way, later moves wait, and only the latest goes after it")
    func onlyTheLatestWaits() async throws {
        let gated = GatedShareHarness()
        try await gated.start()
        for (step, north) in [(1, 100.0), (2, 200), (3, 300)] {
            gated.clock.advance(by: .seconds(31))
            gated.source.report(gated.here(north: north))
            await gated.source.waitUntilHandled()
            if step == 1 {
                await gated.sender.waitForStarts(count: 2)
            }
        }
        #expect(gated.sender.started == [0, 1])

        gated.sender.releaseOne()
        await gated.sender.waitForStarts(count: 3)
        #expect(gated.sender.started == [0, 1, 2])
        #expect(gated.sender.updates.last?.content == .location(gated.here(north: 300)))
        gated.sender.releaseOne()
    }

    @Test("Stopping cancels a move on its way, so the end goes without waiting for the sender to give up")
    func stopCancelsAMoveOnItsWay() async throws {
        let clock = ManualClock(startDate: testStartDate)
        let source = ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.whileInUse)))
        let sender = HangingSender(hangingFrom: 1)
        let share = LocationShare(
            duration: .seconds(3_600),
            precision: .exact,
            source: source,
            sender: sender,
            clock: clock,
            now: { clock.date }
        )
        source.report(location(Places.station, at: clock.date))
        try await share.start()
        await clock.waitForSleepers(count: 2)
        clock.advance(by: .seconds(31))
        source.report(location(Places.station.moved(north: 100), at: clock.date))
        await sender.waitForUpdates(count: 2)

        await share.stop()
        #expect(sender.cancelled == [1])
        #expect(sender.updates.map(\.sequence) == [0, 1, 2])
        #expect(sender.updates.last?.content == .ended(.stopped))
    }

    // MARK: Stale tasks of an earlier start

    @Test("The follow loop and timers of a failed start don't touch the next one")
    func staleTasksAreIgnored() async throws {
        let harness = ShareHarness()
        harness.sender.isFailing = true
        await #expect(throws: PlacesError.sendFailed) { try await harness.start() }
        harness.sender.isFailing = false

        // The next start waits: the only location the source has is too old.
        harness.source.report(location(Places.station, at: testStartDate.addingTimeInterval(-600)))
        let retrying = Task { try await harness.share.start() }
        await harness.source.waitForLocationWatchers(count: 1)
        await harness.source.waitUntilHandled()
        #expect(harness.share.state == .starting)

        await harness.share.sourceEnded(attempt: 1)
        await harness.share.firstLocationTimedOut(attempt: 1)
        await harness.share.receive(.authorizationChanged(LocationAuthorization(access: .denied)), attempt: 1)
        await harness.share.expire(attempt: 1)
        await harness.share.cancelStart(attempt: 1)
        #expect(harness.share.state == .starting)

        harness.source.report(harness.here())
        try await retrying.value
        #expect(harness.share.state == .sharing)
        #expect(harness.sender.updates.map(\.sequence) == [0, 1])
    }

    // MARK: An end date that comes first

    @Test("A share whose end date comes before its first location sends only its end, and its start returns")
    func endDateBeforeTheFirstLocation() async throws {
        let clock = ManualClock(startDate: testStartDate)
        let source = ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.whileInUse)))
        let sender = RecordingSender()
        let end = testStartDate.addingTimeInterval(5)
        let share = LocationShare(
            until: end,
            startingAt: 4,
            precision: .exact,
            source: source,
            sender: sender,
            clock: clock,
            now: { clock.date }
        )
        let starting = Task { try await share.start() }
        await source.waitForLocationWatchers(count: 1)
        await clock.waitForSleepers(count: 2)
        clock.advance(by: .seconds(5))
        try await starting.value

        #expect(sender.updates == [
            LocationShare.Update(sequence: 4, content: .ended(.expired), endDate: end, date: end)
        ])
        #expect(share.state == .ended(.expired))
        await source.waitForLocationWatchers(count: 0)
        clock.advance(by: .seconds(5))
        source.report(location(Places.station, at: clock.date))
        #expect(sender.updates.count == 1)
    }
}
