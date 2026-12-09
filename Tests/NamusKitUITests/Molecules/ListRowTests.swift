import SwiftUI
import Testing
@testable import NamusKitUI

struct ListRowAccessibilityTests {
    @Test("VoiceOver reads a row as one element, its words and trailing content in turn, and skips its leading content")
    func reading() {
        #expect(ListRow<EmptyView, EmptyView>.accessibility == ViewAccessibility(element: .combined))
        #expect(ListRow<EmptyView, EmptyView>.leadingAccessibility.isHidden)
    }
}
