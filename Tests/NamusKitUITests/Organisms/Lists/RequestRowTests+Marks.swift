import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// What was checked about the person, after their name on a request's row.
extension RequestRowTests {
    /// A kind given twice showed two badges, and SwiftUI met two views with one identity.
    @Test("Each kind checked shows once after the name, read as one part")
    func marksOnce() {
        let twice = ProfileSummary(id: "p9", name: "Ravi", verifications: [.phone, .email, .phone])
        let applied = AppliedAccessibilityReading.values(
            in: RequestRow(twice, status: .received, date: Self.moment) {} perform: { _ in }.frame(width: 360)
        )
        #expect(applied.contains(NameMarksLook.accessibility([.phone, .email], highlight: nil)))
        #expect(applied.count { $0 == VerificationKind.phone.badgeAccessibility } == 1, "the phone's badge once")
    }
}
