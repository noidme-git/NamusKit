import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A cart line's photo as VoiceOver meets it: skipped while it loads, once loaded and where there's none, and its
/// button that tries again kept within reach once it failed.
extension CartRowTests {
    /// The photo was hidden whole, so once it failed to load, its Try Again button showed to sighted people alone:
    /// VoiceOver, Voice Control and Full Keyboard Access couldn't reach it.
    @Test("Drawn, a photo that fails to load keeps its button that tries again, read last; any other photo is skipped")
    func failedPhoto() async throws {
        #expect(CartRowLook.photoAccessibility(.loading, isOrdered: false).isHidden)
        #expect(CartRowLook.photoAccessibility(.loaded, isOrdered: false).isHidden)
        #expect(
            CartRowLook.photoAccessibility(.concealed, isOrdered: false).isHidden,
            "a line without a photo says nothing of one"
        )
        #expect(!CartRowLook.photoAccessibility(.failed, isOrdered: false).isHidden)
        #expect(CartRowLook.photoAccessibility(.failed, isOrdered: false).sortPriority < 0, "after the row's controls")
        #expect(CartRowLook.photoFailure(isOrdered: false) == .retry)
        let loader = FakeImageLoader(.failure)
        let drawn = DrawnAccessibility(
            CartRow(Self.shirt, quantity: .constant(1), onRemove: {})
                .frame(width: 360)
                .imageLoader(loader)
        )
        let failedPhoto = CartRowLook.photoAccessibility(.failed, isOrdered: false)
        func retryShows() -> Bool {
            zip(drawn.applied, drawn.applied.dropFirst()).contains {
                $0 == LoadedImageLook.retryAccessibility && $1 == failedPhoto
            }
        }
        // The load runs in the photo's task, which a yield lets finish; the next drawing shows how it ended.
        for _ in 0..<20 where !retryShows() {
            await Task.yield()
            drawn.redraw()
        }
        #expect(retryShows(), "the button that tries again, in a photo VoiceOver reads")
        #expect(!zip(drawn.applied, drawn.applied.dropFirst()).contains {
            $0 == LoadedImageLook.retryAccessibility && $1.isHidden
        })
    }
}
