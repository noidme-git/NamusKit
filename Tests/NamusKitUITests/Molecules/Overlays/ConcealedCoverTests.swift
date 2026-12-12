import SwiftUI
import Testing
@testable import NamusKitUI

/// The cover `concealed(_:label:)` puts over hidden content: the lock and the app's label, read in the content's place.
@MainActor
struct ConcealedCoverTests {
    @Test("While hidden, VoiceOver skips the content, never reading what's hidden, and reads the cover's label")
    func concealed() {
        #expect(ConcealedLook.contentAccessibility(isConcealed: true).isHidden)
        let cover = ConcealedLook.coverAccessibility(label: Text(verbatim: "Visible once you accept"))
        #expect(cover.element == .ignoringParts)
        #expect(cover.label == .words(.given(Text(verbatim: "Visible once you accept"))))
        #expect(!cover.isHidden)
    }
}
