import CoreLocation
import Foundation
import Testing
@testable import NamusKitPlaces

@Suite("How Core Location's values map to the kit's")
struct CoreLocationMappingTests {
    @Test("Each authorization status maps to its access, and denied with Location Services off says so", arguments: [
        (CLAuthorizationStatus.notDetermined, true, LocationAuthorization.Access.notDetermined),
        (.restricted, true, .restricted),
        (.denied, true, .denied),
        (.denied, false, .servicesOff),
        // While in use, which macOS doesn't name but iOS reports: Core Location's raw value 4.
        (CLAuthorizationStatus(rawValue: 4) ?? .notDetermined, true, .granted(.whileInUse)),
        (.authorizedAlways, true, .granted(.always))
    ])
    func authorization(status: CLAuthorizationStatus, servicesEnabled: Bool, access: LocationAuthorization.Access) {
        let system = SystemAuthorization(status: status, accuracy: .fullAccuracy)
        let mapped = LocationAuthorization(system, servicesEnabled: servicesEnabled)
        #expect(mapped == LocationAuthorization(access: access))
    }

    @Test("Reduced accuracy maps to reduced")
    func reducedAccuracy() {
        let system = SystemAuthorization(status: .authorizedAlways, accuracy: .reducedAccuracy)
        #expect(LocationAuthorization(system, servicesEnabled: true).accuracy == .reduced)
    }

    @Test("A valid Core Location location maps to one with its coordinate, accuracy and date")
    func validLocation() throws {
        let system = CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 51.5, longitude: -0.125),
            altitude: 0,
            horizontalAccuracy: 12,
            verticalAccuracy: -1,
            timestamp: testStartDate
        )
        let mapped = try #require(Location(systemLocation: system))
        #expect(mapped == Location(coordinate: coordinate(51.5, -0.125), accuracy: .meters(12), date: testStartDate))
    }

    @Test("An invalid accuracy, negative, not a number or infinite, is left out instead of trapping", arguments: [
        -1, Double.nan, .infinity, -Double.infinity
    ])
    func invalidAccuracy(accuracy: Double) {
        let system = CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 51.5, longitude: -0.125),
            altitude: 0,
            horizontalAccuracy: accuracy,
            verticalAccuracy: -1,
            timestamp: testStartDate
        )
        #expect(Location(systemLocation: system) == nil)
    }

    @Test("Core Location's invalid coordinate is left out")
    func invalidCoordinate() {
        let system = CLLocation(
            coordinate: kCLLocationCoordinate2DInvalid,
            altitude: 0,
            horizontalAccuracy: 10,
            verticalAccuracy: -1,
            timestamp: testStartDate
        )
        #expect(Location(systemLocation: system) == nil)
    }

    @Test("Each activity follows the location with its own live configuration")
    func activities() {
        #expect(SystemLocationSource.Activity.general.configuration == .default)
        #expect(SystemLocationSource.Activity.fitness.configuration == .fitness)
        #expect(SystemLocationSource.Activity.driving.configuration == .automotiveNavigation)
        #expect(SystemLocationSource.Activity.otherVehicle.configuration == .otherNavigation)
        #expect(SystemLocationSource.Activity.flying.configuration == .airborne)
    }

    @Test("A monitor's state maps to a side: satisfied is inside a circle", arguments: [
        (CLMonitor.Event.State.satisfied, RegionState.inside),
        (.unsatisfied, .outside),
        (.unknown, .unknown),
        (.unmonitored, .unknown)
    ])
    func monitorState(state: CLMonitor.Event.State, side: RegionState) {
        #expect(RegionState(state) == side)
    }

    @Test("A monitor's circle maps to a region, and one out of range doesn't")
    func circle() {
        let center = CLLocationCoordinate2D(latitude: -33.8568, longitude: 151.2153)
        let circle = CLMonitor.CircularGeographicCondition(center: center, radius: 150)
        #expect(Region(circle) == Region(center: coordinate(-33.8568, 151.2153), radius: .meters(150)))
        #expect(Region(CLMonitor.CircularGeographicCondition(center: center, radius: -1)) == nil)
        let far = CLLocationCoordinate2D(latitude: 95, longitude: 0)
        #expect(Region(CLMonitor.CircularGeographicCondition(center: far, radius: 10)) == nil)
    }
}
