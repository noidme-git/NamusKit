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
            (.provisional, .limited),
        ]
    )
    func notifications(authorization: NotificationAuthorization, expected: PermissionStatus) {
        #expect(PermissionStatus(authorization) == expected)
    }

    @Test("Every notification authorization maps to a status that allows use exactly when it allows delivery")
    func notificationsAllowUseWhenTheyDeliver() {
        for authorization in NotificationAuthorization.allCases {
            let ask = PermissionAsk(permission: .notifications, status: PermissionStatus(authorization))
            #expect(ask.allowsUse == authorization.allowsDelivery, "\(authorization)")
        }
    }

    @Test(
        "Location: granted is authorized, or limited without Precise Location; services off reads as a refusal",
        arguments: [
            (LocationAuthorization.notDetermined, PermissionStatus.notDetermined),
            (LocationAuthorization(access: .denied), .denied),
            (LocationAuthorization(access: .servicesOff), .denied),
            (LocationAuthorization(access: .restricted), .restricted),
            (LocationAuthorization(access: .granted(.whileInUse)), .authorized),
            (LocationAuthorization(access: .granted(.always)), .authorized),
            (LocationAuthorization(access: .granted(.whileInUse), accuracy: .reduced), .limited),
            (LocationAuthorization(access: .granted(.always), accuracy: .reduced), .limited),
        ]
    )
    func location(authorization: LocationAuthorization, expected: PermissionStatus) {
        #expect(PermissionStatus(authorization) == expected)
    }

    @Test("Every location authorization allows use exactly when it allows updates")
    func locationAllowsUseWhenItUpdates() {
        let accesses: [LocationAuthorization.Access] = [
            .notDetermined, .denied, .restricted, .servicesOff, .granted(.whileInUse), .granted(.always),
        ]
        for access in accesses {
            for accuracy in LocationAuthorization.Accuracy.allCases {
                let authorization = LocationAuthorization(access: access, accuracy: accuracy)
                let ask = PermissionAsk(permission: .location, status: PermissionStatus(authorization))
                #expect(ask.allowsUse == authorization.allowsUpdates, "\(authorization)")
            }
        }
    }

    @Test(
        "Contacts: access to chosen people is limited; the rest keep their names",
        arguments: [
            (CNAuthorizationStatus.notDetermined, PermissionStatus.notDetermined),
            (.restricted, .restricted),
            (.denied, .denied),
            (.authorized, .authorized),
            (.limited, .limited),
        ]
    )
    func contacts(status: CNAuthorizationStatus, expected: PermissionStatus) {
        #expect(PermissionStatus(status) == expected)
    }
}
