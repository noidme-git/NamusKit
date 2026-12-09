import NamusKitUI
import Testing
@testable import NamusKitOnboardingUI

@Suite("A permission ask offers the one thing the person can do, as Apple's rules say")
struct PermissionAskTests {
    @Test("Before the app has asked, every permission offers the system's prompt", arguments: Permission.allCases)
    func notDeterminedRequests(permission: Permission) {
        let ask = PermissionAsk(permission: permission, status: .notDetermined)
        #expect(ask.action == .request)
        #expect(!ask.allowsUse)
    }

    @Test("After a refusal, only Settings changes the answer", arguments: Permission.allCases)
    func deniedOpensSettings(permission: Permission) {
        let ask = PermissionAsk(permission: permission, status: .denied)
        #expect(ask.action == .openSettings)
        #expect(!ask.allowsUse)
    }

    @Test("Allowed in full, there's nothing to do", arguments: Permission.allCases)
    func authorizedOffersNothing(permission: Permission) {
        let ask = PermissionAsk(permission: permission, status: .authorized)
        #expect(ask.action == nil)
        #expect(ask.allowsUse)
    }

    @Test("Restricted, the person can't change it, so there's nothing to offer", arguments: Permission.allCases)
    func restrictedOffersNothing(permission: Permission) {
        let ask = PermissionAsk(permission: permission, status: .restricted)
        #expect(ask.action == nil)
        #expect(!ask.allowsUse)
    }

    @Test("Quiet notifications can still be asked for in full")
    func provisionalNotificationsRequest() {
        let ask = PermissionAsk(permission: .notifications, status: .limited)
        #expect(ask.action == .request)
        #expect(ask.allowsUse)
    }

    @Test("Limited contacts or location change only in Settings", arguments: [Permission.contacts, .location])
    func limitedOthersOpenSettings(permission: Permission) {
        let ask = PermissionAsk(permission: permission, status: .limited)
        #expect(ask.action == .openSettings)
        #expect(ask.allowsUse)
    }
}
