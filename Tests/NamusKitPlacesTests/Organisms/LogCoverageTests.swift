import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitPlaces

/// Every operation in this kit that follows the location, changes state, decides or fails writes to the log it's
/// given: at the level docs/KITS.md sets, under its type's category, and never with where anyone or any place is: no
/// coordinate, no geohash, and geofence identifiers only redacted.
///
/// The tests drive the locator, the share (LogCoverageTests+Sharing.swift) and the geofence monitor
/// (LogCoverageTests+Geofences.swift) over the scripted source, so they sit with the organisms.
/// ``SystemLocationSource`` is driven over a scripted Core Location (LogCoverageTests+System.swift), and the lines
/// about what the system says on its updates and region events through the flags they're logged from.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))

    /// The log every type is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    /// Text the messages must never show: the places' coordinates and geohashes, and the geofences' identifiers.
    let personal: [String] = {
        var texts = ["home", "school", "tiny", "elsewhere", "nowhere"]
        for place in [Places.square, Places.station] {
            texts += [String(place.latitude), String(place.longitude)]
            for length in [5, 6] {
                let cell = Geohash(place, length: length)
                texts += [cell.rawValue, String(cell.center.latitude), String(cell.center.longitude)]
            }
        }
        return texts
    }()

    /// The token a redacted identifier is written as.
    func token(_ identifier: String) -> String {
        redactor.redact(identifier)
    }

    // MARK: The locator

    @Test func aLocatorLogsPermissionTheSearchAndWhatItLeavesOut() async throws {
        let clock = ManualClock(startDate: testStartDate)
        let kept = location(Places.square, at: testStartDate.addingTimeInterval(-600))
        let source = ScriptedLocationSource(location: kept)
        let locator = Locator(source: source, clock: clock, now: { clock.date }, log: log)
        let finding = Task { try await locator.currentLocation(precision: .neighborhood) }
        await source.waitForLocationWatchers(count: 1)
        source.report(location(Places.square, accuracy: 3_000, at: testStartDate))
        source.setAuthorization(LocationAuthorization(access: .granted(.whileInUse), accuracy: .reduced))
        source.reportUnavailable()
        source.report(location(Places.square, accuracy: 50, at: testStartDate))
        _ = try await finding.value

        #expect(sink.entries.map(Written.init) == [
            Written(.info, "places", "Asking for location permission whileInUse"),
            Written(.notice, "places", "Location permission after asking: whileInUse"),
            Written(.info, "places", "Finding the location at neighborhood precision, within 15.0 seconds"),
            Written(.debug, "places", "Left out a location older than the maximum age"),
            Written(
                .debug,
                "places",
                "Kept looking: a location was rougher than the precision needs (best so far: true)"
            ),
            Written(.notice, "places", "Location permission changed to whileInUse, reduced"),
            Written(.debug, "places", "The location is unavailable for now"),
            Written(.info, "places", "Found the location")
        ])
        expectNothingPersonal()
    }

    @Test func aLocatorLogsWhenItCantLookOrTimeRunsOut() async throws {
        let clock = ManualClock(startDate: testStartDate)
        let off = makeLocator(ScriptedLocationSource(authorization: LocationAuthorization(access: .servicesOff)), clock)
        await #expect(throws: PlacesError.notAuthorized(.servicesOff)) { try await off.currentLocation() }

        let silent = grantedSource()
        let timingOut = Task { try await makeLocator(silent, clock).currentLocation(timeout: .seconds(5)) }
        await silent.waitForLocationWatchers(count: 1)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        await #expect(throws: PlacesError.locationUnavailable) { try await timingOut.value }

        let rough = grantedSource()
        let fallingBack = Task {
            try await makeLocator(rough, clock).currentLocation(precision: .exact, timeout: .seconds(5))
        }
        await rough.waitForLocationWatchers(count: 1)
        rough.report(location(Places.square, accuracy: 700, at: clock.date))
        await rough.waitUntilHandled()
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        _ = try await fallingBack.value

        expectEntry(.warning, "places", "Can't find the location: permission is servicesOff")
        expectEntry(.error, "places", "Couldn't find the location: time ran out")
        expectEntry(
            .notice,
            "places",
            "Fell back to the most accurate location so far, rougher than wanted: time ran out"
        )
        expectNothingPersonal()
    }

    @Test func aLocatorLogsWhyItStoppedLooking() async throws {
        let clock = ManualClock(startDate: testStartDate)
        let ending = grantedSource()
        let ended = Task { try await makeLocator(ending, clock).currentLocation() }
        await ending.waitForLocationWatchers(count: 1)
        ending.finishLocationUpdates()
        await #expect(throws: PlacesError.locationUnavailable) { try await ended.value }

        let revoking = grantedSource()
        let revoked = Task { try await makeLocator(revoking, clock).currentLocation() }
        await revoking.waitForLocationWatchers(count: 1)
        revoking.setAuthorization(LocationAuthorization(access: .denied))
        await #expect(throws: PlacesError.notAuthorized(.denied)) { try await revoked.value }

        let waiting = grantedSource()
        let cancelled = Task { try await makeLocator(waiting, clock).currentLocation() }
        await waiting.waitForLocationWatchers(count: 1)
        cancelled.cancel()
        await #expect(throws: PlacesError.cancelled) { try await cancelled.value }

        expectEntry(.error, "places", "Couldn't find the location: the system stopped giving locations")
        expectEntry(.warning, "places", "Stopped looking: permission changed to denied")
        expectEntry(.debug, "places", "Stopped looking: the task was cancelled")
        expectNothingPersonal()
    }

    /// A locator over `source` that logs to the test's log.
    func makeLocator(_ source: ScriptedLocationSource, _ clock: ManualClock) -> Locator {
        Locator(source: source, clock: clock, now: { clock.date }, log: log)
    }

    /// A source whose person lets the app have their location while in use.
    func grantedSource() -> ScriptedLocationSource {
        ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.whileInUse)))
    }

    // MARK: Every type

    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitPlaces")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.categories.values {
            #expect(category.wholeMatch(of: /places(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

/// Which of the kit's public types log, under which category, and why the others don't.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "Locator": "places",
        "LocationShare": "places.sharing",
        "GeofenceMonitor": "places.geofences",
        "SystemLocationSource": "places.system",
        "AreaFeed": "places.area-feed"
    ]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "Coordinate": "A value whose numbers are personal: never logged.",
        "Distance": "A value: pure maths, which its callers log as counts if at all.",
        "Location": "A value whose coordinate is personal: never logged.",
        "Region": "A value whose centre is personal: the monitor logs its geofence by redacted identifier.",
        "RegionState": "A value: the monitor logs the side it confirms.",
        "LocationPrecision": "A value: the services log the precision asked for.",
        "LocationAuthorization": "A value: the services log it by its log name.",
        "LocationUpdate": "A value: the services log each update by its kind, never its location.",
        "RegionUpdate": "A value: the monitor logs each report by its side and redacted identifier.",
        "MonitoredRegion": "A value whose circle is personal: the monitor logs what it takes back, redacted.",
        "LocationSource": "A protocol: its system implementation logs, and the services log what they get from it.",
        "LocationSender": "A protocol the app implements: the share logs each send and its failure.",
        "Geofence": "A value whose identifier can name a place: logged only redacted, by the monitor.",
        "Geohash": "A value that's a location: encoding and decoding are pure, and never logged.",
        "AreaCover": "A value whose cells are a location: pure maths, which its callers log as counts if at all.",
        "AreaScope": "A value whose cells are a location: pure, and never logged.",
        "AreaPost": "A value whose body, author and cells are personal: its readers log counts and redacted IDs.",
        "AreaPostQuery": "A value that says what a person looks for: never logged.",
        "AreaPostError": "A value: the error area posts fail with, which its callers log by its case alone.",
        "AreaPostService": "A protocol: its implementations log by counts and codes; stand-ins don't log.",
        "AreaFeedState": "A value: pure rules on dates that come with the updates, which its users log as counts.",
        "RoundedDistance": "A value: pure rounding for the app to show.",
        "PlacesError": "A value: the error this kit throws, which its callers log by its case and safe details.",
        "ScriptedLocationSource": "A stand-in for tests and previews: like NamusKitTesting's fakes, it doesn't log.",
        "InMemoryAreaPostService": "A stand-in for tests and previews: like NamusKitTesting's fakes, it doesn't log."
    ]
}
