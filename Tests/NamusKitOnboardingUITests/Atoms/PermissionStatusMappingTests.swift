import Contacts
import NamusKitNotifications
import NamusKitUI
import Testing
@testable import NamusKitOnboardingUI

/// A location permission is NamusKitPlacesUI's to map; its tests are there, and the location source's are with the
/// sources.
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
