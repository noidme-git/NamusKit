import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitPlaces

@Suite("Live location sharing: starting and carrying on", .timeLimit(.minutes(1)))
struct LocationShareStartTests {
    // MARK: Starting

    @Test("Starting sends the first location, numbered 0, with the end date, and the share is on")
    func startSendsTheFirstLocation() async throws {
        let harness = ShareHarness(duration: .seconds(3_600))
        let first = harness.here()
        try await harness.start(at: first)

        #expect(harness.sender.updates == [LocationShare.Update(
            sequence: 0,
            content: .location(first),
            endDate: harness.date(after: .seconds(3_600)),
            date: testStartDate
        )])
        #expect(await harness.share.state == .sharing)
        #expect(harness.source.locationWatcherCount == 1)
    }

    @Test("A coarse share sends its cell's centre, never the location itself")
    func coarseShare() async throws {
        let harness = ShareHarness(precision: .district)
        try await harness.start()
        let sent = try #require(harness.sender.locations.first)
        #expect(sent.coordinate == Geohash(Places.station, length: 5).center)
        #expect(sent.coordinate != Places.station)
    }

    @Test("A share made without a precision is a district's, the coarsest")
    func coarsestByDefault() {
        let share = LocationShare(
            duration: .seconds(60),
            source: ScriptedLocationSource(),
            sender: RecordingSender()
        )
        #expect(share.precision == .district)
        #expect(share.policy == .standard)
    }

    @Test("When the app hasn't asked, starting asks for while-in-use access first")
    func startAsks() async throws {
        let harness = ShareHarness(authorization: .notDetermined)
        try await harness.start()
        #expect(harness.source.authorizationRequests == [.whileInUse])
        #expect(harness.sender.updates.count == 1)
    }

    @Test("When the person says no, the share doesn't start and sends nothing")
    func personSaysNo() async throws {
        let harness = ShareHarness(authorization: .notDetermined)
        harness.source.answer = LocationAuthorization(access: .denied)
        await #expect(throws: PlacesError.notAuthorized(.denied)) { try await harness.share.start() }
        #expect(await harness.share.state == .ready)
        #expect(harness.sender.updates.isEmpty)
        #expect(harness.source.locationWatcherCount == 0)
    }

    @Test("Without permission, starting throws the access without asking", arguments: [
        LocationAuthorization.Access.denied, .restricted, .servicesOff
    ])
    func withoutPermission(access: LocationAuthorization.Access) async {
        let harness = ShareHarness(authorization: LocationAuthorization(access: access))
        await #expect(throws: PlacesError.notAuthorized(access)) { try await harness.share.start() }
        #expect(harness.source.authorizationRequests.isEmpty)
        #expect(harness.sender.updates.isEmpty)
    }

    @Test("Starting leaves out a location kept from long ago and waits for a recent one")
    func startWaitsForARecentLocation() async throws {
        let harness = ShareHarness()
        harness.source.report(location(Places.station, at: testStartDate.addingTimeInterval(-600)))
        let starting = Task { try await harness.share.start() }
        await harness.source.waitForLocationWatchers(count: 1)
        await harness.source.waitUntilHandled()
        #expect(harness.sender.updates.isEmpty)

        let recent = harness.here(north: 5)
        harness.source.report(recent)
        try await starting.value
        #expect(harness.sender.locations == [recent])
    }

    @Test("With no recent location in time, the start fails, stops following the location and can try again")
    func startTimesOut() async throws {
        let harness = ShareHarness()
        let starting = Task { try await harness.share.start() }
        await harness.source.waitForLocationWatchers(count: 1)
        await harness.clock.waitForSleepers(count: 1)
        harness.clock.advance(by: .seconds(15))

        await #expect(throws: PlacesError.locationUnavailable) { try await starting.value }
        #expect(await harness.share.state == .ready)
        await harness.source.waitForLocationWatchers(count: 0)
        #expect(harness.sender.updates.isEmpty)

        try await harness.start()
        #expect(await harness.share.state == .sharing)
    }

    @Test("When the first update can't go, the start fails and can try again")
    func firstSendFails() async throws {
        let harness = ShareHarness()
        harness.sender.isFailing = true
        await #expect(throws: PlacesError.sendFailed) { try await harness.start() }
        #expect(await harness.share.state == .ready)
        await harness.source.waitForLocationWatchers(count: 0)

        harness.sender.isFailing = false
        try await harness.start()
        #expect(harness.sender.updates.map(\.sequence) == [0, 1])
        #expect(await harness.share.state == .sharing)
    }

    @Test("A share starts once")
    func startsOnce() async throws {
        let harness = ShareHarness()
        try await harness.start()
        await #expect(throws: PlacesError.alreadyStarted) { try await harness.share.start() }
        await harness.share.stop()
        await #expect(throws: PlacesError.alreadyStarted) { try await harness.share.start() }
    }

    @Test("Stopping while it starts ends the share without sending anything")
    func stopWhileStarting() async throws {
        let harness = ShareHarness()
        let starting = Task { try await harness.share.start() }
        await harness.source.waitForLocationWatchers(count: 1)
        await harness.share.stop()

        await #expect(throws: PlacesError.cancelled) { try await starting.value }
        #expect(await harness.share.state == .ended(.stopped))
        #expect(harness.sender.updates.isEmpty)
        await harness.source.waitForLocationWatchers(count: 0)
    }

    @Test("Cancelling the starting task leaves the share ready, having sent nothing")
    func cancelWhileStarting() async throws {
        let harness = ShareHarness()
        let starting = Task { try await harness.share.start() }
        await harness.source.waitForLocationWatchers(count: 1)
        starting.cancel()

        await #expect(throws: PlacesError.cancelled) { try await starting.value }
        #expect(await harness.share.state == .ready)
        #expect(harness.sender.updates.isEmpty)
    }

    @Test("Stopping while the first update is on its way ends the share with an end after it")
    func stopWhileTheFirstUpdateGoes() async throws {
        let gated = GatedShare()
        let (share, source, sender) = (gated.share, gated.source, gated.sender)
        source.report(location(Places.station, at: testStartDate))
        let starting = Task { try await share.start() }
        await sender.waitForStarts(count: 1)
        let stopping = Task { await share.stop() }

        await #expect(throws: PlacesError.cancelled) { try await starting.value }
        #expect(await share.state == .ended(.stopped))
        #expect(sender.started == [0])
        sender.releaseOne()
        await sender.waitForStarts(count: 2)
        #expect(sender.started == [0, 1])
        sender.releaseOne()
        await stopping.value
        #expect(sender.finished == [0, 1])
    }

    @Test("Cancelling the starting task while the first update is on its way lets it finish, and the share is on")
    func cancelWhileTheFirstUpdateGoes() async throws {
        let gated = GatedShare()
        let (share, source, sender) = (gated.share, gated.source, gated.sender)
        source.report(location(Places.station, at: testStartDate))
        let starting = Task { try await share.start() }
        await sender.waitForStarts(count: 1)
        starting.cancel()
        sender.releaseOne()

        try await starting.value
        #expect(await share.state == .sharing)
        let stopping = Task { await share.stop() }
        await sender.waitForStarts(count: 2)
        sender.releaseOne()
        await stopping.value
        #expect(sender.finished == [0, 1])
    }

    /// A share whose sender holds each update until the test lets it go.
    struct GatedShare {
        let source = ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.whileInUse)))
        let sender = GatedSender()
        let share: LocationShare

        init() {
            let clock = ManualClock(startDate: testStartDate)
            share = LocationShare(
                duration: .seconds(3_600),
                precision: .exact,
                source: source,
                sender: sender,
                clock: clock,
                now: { clock.date }
            )
        }
    }

    @Test("Stopping a share that never started ends it")
    func stopBeforeStart() async {
        let harness = ShareHarness()
        await harness.share.stop()
        #expect(await harness.share.state == .ended(.stopped))
        #expect(harness.sender.updates.isEmpty)
    }

    // MARK: Carrying on after a relaunch

    @Test("A share carried on numbers its updates on and keeps its end date")
    func carriedOn() async throws {
        let clock = ManualClock(startDate: testStartDate)
        let source = ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.always)))
        let sender = RecordingSender()
        let end = testStartDate.addingTimeInterval(1_200)
        let share = LocationShare(
            until: end,
            startingAt: 12,
            precision: .exact,
            policy: LocationShare.Policy(heartbeatInterval: .seconds(3_600)),
            source: source,
            sender: sender,
            clock: clock,
            now: { clock.date }
        )
        source.report(location(Places.station, at: clock.date))
        try await share.start()
        #expect(sender.updates.first?.sequence == 12)
        #expect(sender.updates.first?.endDate == end)

        await clock.waitForSleepers(count: 2)
        clock.advance(by: .seconds(1_200))
        await sender.waitForUpdates(count: 2)
        #expect(sender.updates.last?.sequence == 13)
        #expect(sender.updates.last?.content == .ended(.expired))
    }

    @Test("A share carried on after its end date sends only its end")
    func carriedOnTooLate() async throws {
        let clock = ManualClock(startDate: testStartDate)
        let sender = RecordingSender()
        let end = testStartDate.addingTimeInterval(-1)
        let share = LocationShare(
            until: end,
            startingAt: 7,
            source: ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.always))),
            sender: sender,
            clock: clock,
            now: { clock.date }
        )
        try await share.start()
        #expect(sender.updates == [
            LocationShare.Update(sequence: 7, content: .ended(.expired), endDate: end, date: testStartDate)
        ])
        #expect(await share.state == .ended(.expired))
    }

    @Test("An update decodes what it encodes")
    func updateCoding() throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        for content in [
            LocationShare.Content.location(location(Places.square, at: testStartDate)),
            .ended(.authorizationRevoked)
        ] {
            let update = LocationShare.Update(
                sequence: 3,
                content: content,
                endDate: testStartDate,
                date: testStartDate
            )
            #expect(try decoder.decode(LocationShare.Update.self, from: encoder.encode(update)) == update)
        }
    }
}
