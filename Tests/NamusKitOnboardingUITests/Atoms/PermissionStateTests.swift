import NamusKitUI
import Testing
@testable import NamusKitOnboardingUI

@Suite("A permission's state offers the one thing the person can do, as Apple's rules say")
struct PermissionStateTests {
    @Test("Before the app has asked, every permission offers the system's prompt", arguments: Permission.allCases)
    func notDeterminedRequests(permission: Permission) {
        let state = PermissionState(permission: permission, status: .notDetermined)
        #expect(state.action == .request)
        #expect(!state.allowsUse)
    }

    @Test("After a refusal, only Settings changes the answer", arguments: Permission.allCases)
    func deniedOpensSettings(permission: Permission) {
        let state = PermissionState(permission: permission, status: .denied)
        #expect(state.action == .openSettings)
        #expect(!state.allowsUse)
    }

    @Test("Allowed in full, there's nothing to do", arguments: Permission.allCases)
    func authorizedOffersNothing(permission: Permission) {
        let state = PermissionState(permission: permission, status: .authorized)
        #expect(state.action == nil)
        #expect(state.allowsUse)
    }

    @Test("Restricted, the person can't change it, so there's nothing to offer", arguments: Permission.allCases)
    func restrictedOffersNothing(permission: Permission) {
        let state = PermissionState(permission: permission, status: .restricted)
        #expect(state.action == nil)
        #expect(!state.allowsUse)
    }

    @Test("Quiet notifications can still be asked for in full")
    func provisionalNotificationsRequest() {
        let state = PermissionState(permission: .notifications, status: .limited)
        #expect(state.action == .request)
        #expect(state.allowsUse)
    }

    @Test("A state allows use exactly when its status does", arguments: Permission.allCases)
    func allowsUseAsItsStatusDoes(permission: Permission) {
        for status in PermissionStatus.allCases {
            #expect(PermissionState(permission: permission, status: status).allowsUse == status.allowsUse, "\(status)")
        }
    }

    @Test("Limited contacts or location offer Settings", arguments: [Permission.contacts, .location])
    func limitedOthersOpenSettings(permission: Permission) {
        let state = PermissionState(permission: permission, status: .limited)
        #expect(state.action == .openSettings)
        #expect(state.allowsUse)
    }
}
