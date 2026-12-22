import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitUI
import SwiftUI
import Testing
@testable import NamusKitPlacesUI

@Suite("Places' values as UI's")
struct AdapterTests {
    @Test("A location permission shows as the one permission status every screen kit shows for it", arguments: [
        (LocationAuthorization.notDetermined, PermissionStatus.notDetermined),
        (LocationAuthorization(access: .denied), .denied),
        (LocationAuthorization(access: .servicesOff), .restricted),
        (LocationAuthorization(access: .restricted), .restricted),
        (LocationAuthorization(access: .granted(.whileInUse)), .authorized),
        (LocationAuthorization(access: .granted(.always)), .authorized),
        (LocationAuthorization(access: .granted(.whileInUse), accuracy: .reduced), .limited),
        (LocationAuthorization(access: .granted(.always), accuracy: .reduced), .limited)
    ])
    func permission(_ authorization: LocationAuthorization, _ status: PermissionStatus) {
        #expect(PermissionStatus(authorization) == status)
    }

    @Test("Every location permission's status allows use exactly when the permission allows updates")
    func permissionAllowsUseWhenItUpdates() {
        let accesses: [LocationAuthorization.Access] = [
            .notDetermined, .denied, .restricted, .servicesOff, .granted(.whileInUse), .granted(.always)
        ]
        for access in accesses {
            for accuracy in LocationAuthorization.Accuracy.allCases {
                let authorization = LocationAuthorization(access: access, accuracy: accuracy)
                #expect(PermissionStatus(authorization).allowsUse == authorization.allowsUpdates, "\(authorization)")
            }
        }
    }

    @Test("A place's summary has its words as they are, and a distance only where it's honest")
    func placeSummary() {
        let image = ImageReference(id: "snapshot-1")
        let place = Place(
            id: "p1",
            name: "Corner Café",
            address: "1 High Street",
            coordinate: Spot.cafe,
            systemImage: "cup.and.saucer",
            snapshot: image
        )
        let summary = PlaceSummary(place, distance: ApproximateDistance(.kilometers(12), precision: .district))
        #expect(summary.id == "p1")
        #expect(summary.name == Text(verbatim: "Corner Café"))
        #expect(summary.address == Text(verbatim: "1 High Street"))
        #expect(summary.systemImage == "cup.and.saucer")
        #expect(summary.snapshot == image)
        #expect(summary.distance?.converted(to: .kilometers).value == 10)

        let near = PlaceSummary(place, distance: ApproximateDistance(.kilometers(2), precision: .district))
        #expect(near.distance == nil)
        #expect(PlaceSummary(place, distance: nil).distance == nil)
        #expect(PlaceSummary(Place(id: "p2", name: "Park", coordinate: Spot.home), distance: nil).address == nil)
    }

    @Test("Places' errors say what they mean for the person", arguments: [
        (PlacesError.notAuthorized(.denied), PlacesUIError.notAuthorized(.denied)),
        (.locationUnavailable, .locationUnavailable),
        (.sendFailed, .sendFailed),
        (.alreadyStarted, .alreadySharing),
        (.ended(.expired), .notSharing),
        (.cancelled, .cancelled),
        (.tooManyGeofences(limit: 20), .locationUnavailable)
    ])
    func placesErrors(_ error: PlacesError, _ expected: PlacesUIError) {
        #expect(PlacesUIError(error) == expected)
    }

    @Test("An error logs its case and safe details only")
    func errorLogDescription() {
        #expect(PlacesUIError.notAuthorized(.servicesOff).logDescription == "PlacesUIError.notAuthorized servicesOff")
        #expect(PlacesUIError.tooManyRecipients(limit: 3).logDescription == "PlacesUIError.tooManyRecipients 3")
        #expect(PlacesUIError.notAuthorized(.granted(.always)).logDescription == "PlacesUIError.notAuthorized always")
        #expect(PlacesUIError.searchFailed.isRefusal == false)
        #expect(PlacesUIError.noRecipients.isRefusal)
        #expect(PlacesUIError.lowPowerMode.isRefusal)
        #expect(PlacesUIError.lowPowerMode.logDescription == "PlacesUIError.lowPowerMode")
    }

    @Test("A channel is current only for the person's own cell, and is identified by it")
    func channel() {
        let cell = Geohash(Spot.home, length: 5)
        #expect(NearbyChannel(geohash: cell, direction: nil).isCurrent)
        #expect(NearbyChannel(geohash: cell, direction: .north).isCurrent == false)
        #expect(NearbyChannel(geohash: cell, direction: nil).id == cell)
    }
}

@Suite("A live share's summary")
struct LiveShareTests {
    let start = Date(timeIntervalSince1970: 1_767_225_600)

    func share(endingIn seconds: TimeInterval, phase: LiveShare.Phase = .sharing) -> LiveShare {
        LiveShare(
            id: UUID(),
            recipient: "chat",
            precision: .exact,
            startDate: start,
            endDate: start.addingTimeInterval(seconds),
            phase: phase
        )
    }

    static let timesLeft: [(seconds: TimeInterval, minutes: Int64)] = [
        (2_670, 45),
        (30, 1),
        (3_600, 60),
        (0, 0),
        (-90, 0)
    ]

    @Test("The time left rounds up to a whole minute, so it never reads as over while some is left",
          arguments: timesLeft)
    func timeLeft(_ case: (seconds: TimeInterval, minutes: Int64)) {
        #expect(share(endingIn: `case`.seconds).timeLeft(at: start) == .seconds(`case`.minutes * 60))
    }

    @Test("An ended share has no time left, and no words for it")
    func endedHasNone() {
        let ended = share(endingIn: 600, phase: .ended(.stopped))
        #expect(ended.timeLeft(at: start) == .zero)
        #expect(ended.timeLeftText(at: start) == nil)
        #expect(ended.isActive == false)
        #expect(share(endingIn: 600).timeLeftText(at: start) != nil)
        #expect(share(endingIn: 600, phase: .starting).isActive)
    }

    @Test("A share's own reasons map to the summary's", arguments: [
        (LocationShare.EndReason.expired, LiveShare.EndReason.expired),
        (.stopped, .stopped),
        (.authorizationRevoked, .authorizationRevoked),
        (.locationUnavailable, .locationUnavailable)
    ])
    func endReasons(_ reason: LocationShare.EndReason, _ expected: LiveShare.EndReason) {
        #expect(LiveShare.EndReason(reason) == expected)
    }

    /// A failure, the end it shows as, and the end its recipient is told.
    struct Failure: Sendable {
        var error: PlacesUIError
        var shown: LiveShare.EndReason
        var told: LocationShare.EndReason

        init(_ error: PlacesUIError, _ shown: LiveShare.EndReason, _ told: LocationShare.EndReason) {
            self.error = error
            self.shown = shown
            self.told = told
        }
    }

    static let failures: [Failure] = [
        Failure(.notAuthorized(.denied), .authorizationRevoked, .authorizationRevoked),
        Failure(.locationUnavailable, .locationUnavailable, .locationUnavailable),
        Failure(.cancelled, .stopped, .stopped),
        Failure(.lowPowerMode, .lowPowerMode, .stopped),
        Failure(.sendFailed, .failed(.sendFailed), .stopped)
    ]

    @Test("A failure ends a share for its cause, and the recipient is told it in a share's words", arguments: failures)
    func failure(_ failure: Failure) {
        #expect(LiveShare.EndReason(failure: failure.error) == failure.shown)
        #expect(failure.shown.sharedReason == failure.told)
        #expect(LiveShare.EndReason.expired.sharedReason == .expired)
    }

    @Test("Phases and reasons have names for logs, with errors only by case")
    func logNames() {
        #expect(LiveShare.Phase.ended(.lowPowerMode).logName == "ended (lowPowerMode)")
        #expect(LiveShare.EndReason.failed(.sendFailed).logName == "failed (PlacesUIError.sendFailed)")
    }
}
