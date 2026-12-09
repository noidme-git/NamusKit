import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct BannerTests {
    @Test("The close button sets its binding to false, whatever the motion", arguments: Theme.MotionStyle.allCases)
    func closeDismisses(motion: Theme.MotionStyle) {
        let presentation = Presentation()
        let isPresented = Binding(get: { presentation.isPresented }, set: { presentation.isPresented = $0 })
        BannerCloseButton.close(isPresented, motion: motion)
        #expect(presentation.isPresented == false)
        #expect(presentation.changes == 1)
    }
}

/// Where a test keeps a banner's `isPresented`, counting how often it's set.
@MainActor
private final class Presentation {
    var isPresented = true {
        didSet { changes += 1 }
    }
    var changes = 0
}
