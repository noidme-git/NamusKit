import Foundation
import Testing
@testable import NamusKitPlaces

@Suite("The share's pacing, the geofence debounce and the location search")
struct DecisionTests {
    // MARK: The share's policy

    let policy = LocationShare.Policy.standard

    @Test("The standard policy: 30 s apart, 25 m moved, a heartbeat every 5 minutes, fixes up to 2 minutes old")
    func standardPolicy() {
        #expect(policy.minimumInterval == .seconds(30))
        #expect(policy.minimumDistance == .meters(25))
        #expect(policy.heartbeatInterval == .seconds(300))
        #expect(policy.maximumLocationAge == .seconds(120))
        #expect(policy.firstLocationTimeout == .seconds(15))
    }

    @Test("A policy takes any numbers that make sense, a heartbeat as short as the interval included")
    func policyBounds() {
        let tight = LocationShare.Policy(
            minimumInterval: .zero,
            minimumDistance: .zero,
            heartbeatInterval: .milliseconds(1),
            maximumLocationAge: .zero,
            firstLocationTimeout: .milliseconds(1)
        )
        #expect(tight.heartbeatInterval == .milliseconds(1))
        let even = LocationShare.Policy(minimumInterval: .seconds(60), heartbeatInterval: .seconds(60))
        #expect(even.heartbeatInterval == even.minimumInterval)
    }

    #if os(macOS)
    // Exit tests run only where a test can start another process.
    @Test("A policy with no heartbeat, a negative interval, distance or age, or no first wait doesn't make")
    func policyRejects() async {
        await #expect(processExitsWith: .failure) { _ = LocationShare.Policy(heartbeatInterval: .zero) }
        await #expect(processExitsWith: .failure) { _ = LocationShare.Policy(heartbeatInterval: .seconds(-5)) }
        await #expect(processExitsWith: .failure) { _ = LocationShare.Policy(minimumInterval: .seconds(-1)) }
        await #expect(processExitsWith: .failure) {
            _ = LocationShare.Policy(minimumInterval: .seconds(60), heartbeatInterval: .seconds(30))
        }
        await #expect(processExitsWith: .failure) { _ = LocationShare.Policy(minimumDistance: .meters(-1)) }
        await #expect(processExitsWith: .failure) { _ = LocationShare.Policy(minimumDistance: .meters(.infinity)) }
        await #expect(processExitsWith: .failure) { _ = LocationShare.Policy(maximumLocationAge: .seconds(-1)) }
        await #expect(processExitsWith: .failure) { _ = LocationShare.Policy(firstLocationTimeout: .zero) }
    }
    #endif

    @Test("A location goes only after moving more than the minimum distance")
    func movingFarEnough() {
        let last = location(Places.station, at: testStartDate)
        func step(north: Double) -> PacingStep {
            policy.step(
                for: location(Places.station.moved(north: north), at: testStartDate),
                lastSent: last,
                lastSentAt: .zero,
                now: .seconds(60)
            )
        }
        #expect(step(north: 0) == .skip)
        #expect(step(north: 24.9) == .skip)
        #expect(step(north: 25.1) == .send)
        #expect(step(north: 500) == .send)
    }

    @Test("A move that comes too soon waits for the minimum interval after the last update")
    func movingTooSoon() {
        let last = location(Places.station, at: testStartDate)
        let moved = location(Places.station.moved(north: 100), at: testStartDate)
        let lastSentAt = Duration.seconds(100)
        #expect(policy.step(for: moved, lastSent: last, lastSentAt: lastSentAt, now: .seconds(110))
            == .wait(until: .seconds(130)))
        #expect(policy.step(for: moved, lastSent: last, lastSentAt: lastSentAt, now: .seconds(130)) == .send)
    }

    @Test("A location is fresh up to the maximum age, and one from the future is too")
    func freshness() {
        let now = testStartDate
        #expect(policy.isFresh(location(Places.station, at: now), now: now))
        #expect(policy.isFresh(location(Places.station, at: now.addingTimeInterval(-120)), now: now))
        #expect(policy.isFresh(location(Places.station, at: now.addingTimeInterval(-121)), now: now) == false)
        #expect(policy.isFresh(location(Places.station, at: now.addingTimeInterval(5)), now: now))
    }

    // MARK: The geofence debounce

    @Test("A first side, with nothing assumed, is learned without a crossing")
    func firstSideIsLearned() {
        var tracker = RegionTracker(assuming: .unknown)
        #expect(tracker.receive(.inside, at: testStartDate) == .pending(generation: 1))
        #expect(tracker.confirm(1) == .learned(.inside))
        #expect(tracker.confirmed == .inside)
        #expect(tracker.pending == nil)
    }

    @Test("The baseline is the side confirmed, or, while the first is learned, the side reported")
    func baseline() {
        var tracker = RegionTracker(assuming: .unknown)
        #expect(tracker.baseline == .unknown)
        #expect(tracker.receive(.outside, at: testStartDate) == .pending(generation: 1))
        #expect(tracker.baseline == .outside)
        #expect(tracker.receive(.inside, at: testStartDate) == .pending(generation: 2))
        #expect(tracker.baseline == .inside)
        #expect(tracker.confirm(2) == .learned(.inside))
        #expect(tracker.receive(.outside, at: testStartDate) == .pending(generation: 3))
        #expect(tracker.baseline == .inside)
        #expect(RegionTracker(assuming: .outside).baseline == .outside)
        #expect(RegionTracker(takenBackAt: .inside).baseline == .inside)
    }

    @Test("A new side that lasts is a crossing, dated when it was first reported")
    func crossing() {
        var tracker = RegionTracker(assuming: .outside)
        let first = testStartDate.addingTimeInterval(10)
        #expect(tracker.receive(.inside, at: first) == .pending(generation: 1))
        #expect(tracker.receive(.inside, at: first.addingTimeInterval(5)) == .alreadyPending)
        #expect(tracker.confirm(1) == .crossed(.entered, date: first))
        #expect(tracker.receive(.outside, at: first.addingTimeInterval(60)) == .pending(generation: 2))
        #expect(tracker.confirm(2) == .crossed(.exited, date: first.addingTimeInterval(60)))
        #expect(tracker.confirmed == .outside)
    }

    @Test("Going back before the debounce drops the pending side, and its confirmation finds nothing")
    func flicker() {
        var tracker = RegionTracker(assuming: .inside)
        #expect(tracker.receive(.outside, at: testStartDate) == .pending(generation: 1))
        #expect(tracker.receive(.inside, at: testStartDate) == .droppedFlicker)
        #expect(tracker.confirm(1) == .stale)
        #expect(tracker.confirmed == .inside)
    }

    @Test("The same side again, and unknown, change nothing")
    func nothingChanges() {
        var tracker = RegionTracker(assuming: .inside)
        #expect(tracker.receive(.inside, at: testStartDate) == .unchanged)
        #expect(tracker.receive(.unknown, at: testStartDate) == .ignored)
        #expect(tracker.confirmed == .inside)
        #expect(tracker.pending == nil)
    }

    @Test("A newer pending side replaces an older one, whose confirmation is then stale")
    func replacedPending() {
        var tracker = RegionTracker(assuming: .unknown)
        #expect(tracker.receive(.inside, at: testStartDate) == .pending(generation: 1))
        #expect(tracker.receive(.outside, at: testStartDate) == .pending(generation: 2))
        #expect(tracker.confirm(1) == .stale)
        #expect(tracker.confirm(2) == .learned(.outside))
    }

    // MARK: The location search

    @Test("The first recent location accurate enough for the precision ends the search")
    func searchFinds() {
        var search = LocationSearch(precision: .exact, maximumAge: .seconds(60))
        let good = location(Places.station, accuracy: 50, at: testStartDate)
        #expect(search.receive(.location(good), now: testStartDate) == .found(good))
    }

    @Test("Old locations are left out, and the most accurate rough one is kept for later")
    func searchKeepsTheBest() {
        var search = LocationSearch(precision: .exact, maximumAge: .seconds(60))
        let now = testStartDate
        let old = location(Places.station, accuracy: 5, at: now.addingTimeInterval(-61))
        let rough = location(Places.station, accuracy: 800, at: now)
        let lessRough = location(Places.station, accuracy: 300, at: now)
        let rougher = location(Places.station, accuracy: 2_000, at: now)
        #expect(search.receive(.location(old), now: now) == .stale)
        #expect(search.receive(.location(rough), now: now) == .rough(isBest: true))
        #expect(search.receive(.location(lessRough), now: now) == .rough(isBest: true))
        #expect(search.receive(.location(rougher), now: now) == .rough(isBest: false))
        #expect(search.best == lessRough)
    }

    @Test("What's accurate enough depends on the precision")
    func searchAccuracyByPrecision() {
        let now = testStartDate
        let fix = location(Places.station, accuracy: 900, at: now)
        var exact = LocationSearch(precision: .exact, maximumAge: .seconds(60))
        var neighborhood = LocationSearch(precision: .neighborhood, maximumAge: .seconds(60))
        var district = LocationSearch(precision: .district, maximumAge: .seconds(60))
        #expect(exact.receive(.location(fix), now: now) == .rough(isBest: true))
        #expect(neighborhood.receive(.location(fix), now: now) == .found(fix))
        let townWide = location(Places.station, accuracy: 4_000, at: now)
        #expect(district.receive(.location(townWide), now: now) == .found(townWide))
    }

    @Test("The search passes on permission changes and unavailability")
    func searchPassesOnTheRest() {
        var search = LocationSearch(precision: .district, maximumAge: .seconds(60))
        let denied = LocationAuthorization(access: .denied)
        #expect(search.receive(.authorizationChanged(denied), now: testStartDate) == .authorizationChanged(denied))
        #expect(search.receive(.unavailable, now: testStartDate) == .unavailable)
    }
}
