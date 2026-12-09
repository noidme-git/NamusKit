import Testing
@testable import NamusKitUI

struct PermissionStatusTests {
    @Test("The app may use what was allowed in full or in part, and nothing else", arguments: [
        (PermissionStatus.authorized, true),
        (.limited, true),
        (.notDetermined, false),
        (.denied, false),
        (.restricted, false)
    ])
    func allowsUse(status: PermissionStatus, allows: Bool) {
        #expect(status.allowsUse == allows)
    }
}
