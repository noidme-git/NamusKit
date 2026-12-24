import NamusKitUITesting
import Testing

/// A view's content transition, such as a symbol replaced by the next, is set in one place, the theme's motion
/// (`motionSymbolSwap()`), so every part that swaps a symbol answers Reduce Motion alike. The Mac draws no animation
/// off screen, so the transitions are read where the kit's sources set them, through ``ContentTransitionSources``.
struct ContentTransitionTests {
    /// CopyableText replaced its copy button's symbol with the system's effect even where motion was reduced, as it set
    /// its own content transition, and SelectionMark wrote the rule out again by itself.
    @Test("No part sets a content transition of its own: each swaps its symbols through the theme's motion")
    func oneOwner() throws {
        let setters = try ContentTransitionSources.ownContentTransitions()
        #expect(setters.isEmpty, "\(setters)")
    }
}
