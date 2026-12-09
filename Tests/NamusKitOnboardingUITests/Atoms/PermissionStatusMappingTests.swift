import Contacts
import NamusKitNotifications
import NamusKitPlaces
import NamusKitUI
import Testing
@testable import NamusKitOnboardingUI

@Suite("Each framework's permission maps into the one status a screen shows")
struct PermissionStatusMappingTests {
    @Test(
        "Notifications: quiet, provisional ones are limited; the rest keep their names",
        arguments: [
            (NotificationAuthorization.notDetermined, PermissionStatus.notDetermined),
            (.denied, .denied),
            (.authorized, .authorized),
            (.provisional, .limited)
        ]
    )
    func notifications(authorization: NotificationAuthorization, expected: PermissionStatus) {
        #expect(PermissionStatus(authorization) == expected)
    }

    @Test("Every notification authorization maps to a status that allows use exactly when it allows delivery")
    func notificationsAllowUseWhenTheyDeliver() {
        for authorization in NotificationAuthorization.allCases {
            let state = PermissionState(permission: .notifications, status: PermissionStatus(authorization))
            #expect(state.allowsUse == authorization.allowsDelivery, "\(authorization)")
        }
    }

    @Test(
        "Location: granted is authorized, or limited without Precise Location; services off is restricted",
        arguments: [
            (LocationAuthorization.notDetermined, PermissionStatus.notDetermined),
            (LocationAuthorization(access: .denied), .denied),
            (LocationAuthorization(access: .servicesOff), .restricted),
            (LocationAuthorization(access: .restricted), .restricted),
            (LocationAuthorization(access: .granted(.whileInUse)), .authorized),
            (LocationAuthorization(access: .granted(.always)), .authorized),
            (LocationAuthorization(access: .granted(.whileInUse), accuracy: .reduced), .limited),
            (LocationAuthorization(access: .granted(.always), accuracy: .reduced), .limited)
        ]
    )
    func location(authorization: LocationAuthorization, expected: PermissionStatus) {
        #expect(PermissionStatus(authorization) == expected)
    }

    @Test("Location Services off for the whole device offers nothing, since the app's Settings page can't turn it on")
    func servicesOffOffersNothing() {
        let status = PermissionStatus(LocationAuthorization(access: .servicesOff))
        #expect(PermissionState(permission: .location, status: status).action == nil)
    }

    @Test("Every location authorization allows use exactly when it allows updates")
    func locationAllowsUseWhenItUpdates() {
        let accesses: [LocationAuthorization.Access] = [
            .notDetermined, .denied, .restricted, .servicesOff, .granted(.whileInUse), .granted(.always)
        ]
        for access in accesses {
            for accuracy in LocationAuthorization.Accuracy.allCases {
                let authorization = LocationAuthorization(access: access, accuracy: accuracy)
                let state = PermissionState(permission: .location, status: PermissionStatus(authorization))
                #expect(state.allowsUse == authorization.allowsUpdates, "\(authorization)")
            }
        }
    }

    /// The address book's statuses and what they map to. Access to chosen people exists only on iOS.
    static var contactStatuses: [(CNAuthorizationStatus, PermissionStatus)] {
        var statuses: [(CNAuthorizationStatus, PermissionStatus)] = [
            (.notDetermined, .notDetermined),
            (.restricted, .restricted),
            (.denied, .denied),
            (.authorized, .authorized)
        ]
        #if os(iOS)
        statuses.append((.limited, .limited))
        #endif
        return statuses
    }

    @Test("Contacts: access to chosen people is limited; the rest keep their names", arguments: contactStatuses)
    func contacts(status: CNAuthorizationStatus, expected: PermissionStatus) {
        #expect(PermissionStatus(status) == expected)
    }
}
