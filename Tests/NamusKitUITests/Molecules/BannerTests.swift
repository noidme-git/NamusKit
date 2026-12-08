import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct BannerTests {
    @Test("The close button sets its binding to false, with Reduce Motion on or off", arguments: [false, true])
    func closeDismisses(reduceMotion: Bool) {
        let presentation = Presentation()
        let isPresented = Binding(get: { presentation.isPresented }, set: { presentation.isPresented = $0 })
        BannerCloseButton.close(isPresented, reduceMotion: reduceMotion)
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
