import Testing

/// A view's content transition, such as a symbol replaced by the next, is set in one place, the theme's motion
/// (`motionSymbolSwap()`), so every part that swaps a symbol answers Reduce Motion alike. The Mac draws no animation
/// off screen, so the transitions are read where the kit's sources set them, through ``ContentTransitionSources``.
struct ContentTransitionTests {
    /// The files that still set a symbol's content transition themselves, since the organisms branches change them
    /// too: a known issue until that merge, so the test fails once none of them does, and the list goes with the last.
    static let awaitingMerge: Set<String> = ["Atoms/Marks/SelectionMark.swift"]

    /// CopyableText replaced its copy button's symbol with the system's effect even where motion was reduced, as it set
    /// its own content transition, and SelectionMark wrote the rule out again by itself.
    @Test("No part sets a content transition of its own: each swaps its symbols through the theme's motion")
    func oneOwner() throws {
        let setters = try ContentTransitionSources.ownContentTransitions()
        let others = setters.filter { Self.awaitingMerge.contains($0.path) == false }
        #expect(others.isEmpty, "\(others)")
        let waiting = setters.filter { Self.awaitingMerge.contains($0.path) }
        withKnownIssue("SelectionMark changes on the organisms branches too, so it moves after that merge") {
            #expect(waiting.isEmpty, "\(waiting)")
        }
    }
}
