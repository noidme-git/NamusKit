import Foundation
import Testing
@testable import NamusKitPlaces

@Suite("Regions, permissions and errors")
struct RegionTests {
    let home = Region(center: Places.square, radius: .meters(150))

    // MARK: Regions

    @Test("A region contains the points within its radius, its edge included")
    func containsPoints() {
        #expect(home.contains(Places.square))
        #expect(home.contains(Places.square.moved(north: 149)))
        #expect(home.contains(Places.square.moved(east: -100)))
        #expect(home.contains(Places.square.moved(north: 151)) == false)
        #expect(Region(center: Places.square, radius: .zero).contains(Places.square))
    }

    @Test("A location is inside only when all of its accuracy is, outside only when none is, and unknown between")
    func stateOfLocations() {
        func state(north: Double, accuracy: Double) -> RegionState {
            home.state(of: location(Places.square.moved(north: north), accuracy: accuracy, at: testStartDate))
        }
        #expect(state(north: 50, accuracy: 50) == .inside)
        #expect(state(north: 100, accuracy: 49) == .inside)
        #expect(state(north: 100, accuracy: 60) == .unknown)
        #expect(state(north: 300, accuracy: 100) == .outside)
        #expect(state(north: 300, accuracy: 160) == .unknown)
        #expect(state(north: 0, accuracy: 1_000) == .unknown)
    }

    @Test("A region decodes what it encodes, and refuses a negative radius")
    func regionCoding() throws {
        #expect(try JSONDecoder().decode(Region.self, from: JSONEncoder().encode(home)) == home)
        let negative = Data(#"{"center": {"latitude": 1, "longitude": 2}, "radius": -5}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(Region.self, from: negative) }
    }

    @Test("A geofence decodes what it encodes")
    func geofenceCoding() throws {
        let geofence = Geofence(id: "school", region: home)
        #expect(try JSONDecoder().decode(Geofence.self, from: JSONEncoder().encode(geofence)) == geofence)
    }

    // MARK: Permissions

    @Test("Only granted access allows updates", arguments: [
        (LocationAuthorization.Access.notDetermined, false),
        (.denied, false),
        (.restricted, false),
        (.servicesOff, false),
        (.granted(.whileInUse), true),
        (.granted(.always), true)
    ])
    func allowsUpdates(access: LocationAuthorization.Access, allows: Bool) {
        #expect(LocationAuthorization(access: access).allowsUpdates == allows)
        #expect(LocationAuthorization(access: access, accuracy: .reduced).allowsUpdates == allows)
    }

    @Test("The system can ask until the person answers, and once more to go from while in use to always")
    func canAsk() {
        let notAsked = LocationAuthorization.notDetermined
        #expect(notAsked.canAsk(for: .whileInUse, hasAskedForAlways: false))
        #expect(notAsked.canAsk(for: .always, hasAskedForAlways: true))

        let whileInUse = LocationAuthorization(access: .granted(.whileInUse))
        #expect(whileInUse.canAsk(for: .whileInUse, hasAskedForAlways: false) == false)
        #expect(whileInUse.canAsk(for: .always, hasAskedForAlways: false))
        #expect(whileInUse.canAsk(for: .always, hasAskedForAlways: true) == false)

        for access in [LocationAuthorization.Access.denied, .restricted, .servicesOff, .granted(.always)] {
            for scope in LocationAuthorization.Scope.allCases {
                #expect(LocationAuthorization(access: access).canAsk(for: scope, hasAskedForAlways: false) == false)
            }
        }
    }

    @Test("A permission's log name says its access and a reduced accuracy, nothing else")
    func permissionLogNames() {
        #expect(LocationAuthorization.notDetermined.logName == "notDetermined")
        #expect(LocationAuthorization(access: .granted(.always)).logName == "always")
        let reduced = LocationAuthorization(access: .granted(.whileInUse), accuracy: .reduced)
        #expect(reduced.logName == "whileInUse, reduced")
        #expect(LocationAuthorization(access: .servicesOff).logName == "servicesOff")
    }

    @Test("A permission decodes what it encodes")
    func permissionCoding() throws {
        for access in [LocationAuthorization.Access.denied, .granted(.always), .granted(.whileInUse)] {
            let authorization = LocationAuthorization(access: access, accuracy: .reduced)
            let data = try JSONEncoder().encode(authorization)
            #expect(try JSONDecoder().decode(LocationAuthorization.self, from: data) == authorization)
        }
    }

    // MARK: Errors

    @Test("An error's log description says its case and only safe details")
    func errorLogDescriptions() {
        #expect(PlacesError.notAuthorized(.servicesOff).logDescription == "PlacesError.notAuthorized servicesOff")
        #expect(PlacesError.tooManyGeofences(limit: 20).logDescription == "PlacesError.tooManyGeofences 20")
        #expect(PlacesError.locationUnavailable.logDescription == "PlacesError.locationUnavailable")
        #expect(PlacesError.sendFailed.logDescription == "PlacesError.sendFailed")
        #expect(PlacesError.alreadyStarted.logDescription == "PlacesError.alreadyStarted")
        #expect(PlacesError.cancelled.logDescription == "PlacesError.cancelled")
    }
}
