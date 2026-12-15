import Testing

/// A view's content transition, such as a symbol replaced by the next, is set in one place, the theme's motion
/// (`motionSymbolSwap()`), so every part that swaps a symbol answers Reduce Motion alike. The Mac draws no animation
/// off screen, so a transition is read where the kit's sources set it.
struct ContentTransitionTests {
    /// The motion owner's file, the one place a content transition is set.
    static let owner = "Atoms/Styles/View+MotionSymbolSwap.swift"

    /// The files that still set a symbol's content transition themselves, since the organisms branches change them
    /// too: a known issue until that merge, so the test fails once none of them does, and the list goes with the last.
    static let awaitingMerge: Set<String> = ["Atoms/Marks/SelectionMark.swift"]

    /// Where a file sets a content transition of its own.
    struct Setter: CustomStringConvertible {
        /// The file, under the kit's sources, such as "Molecules/CopyableText.swift".
        let path: String
        /// The line, counted from 1.
        let line: Int

        var description: String {
            "\(path):\(line)"
        }
    }

    /// CopyableText replaced its copy button's symbol with the system's effect even where motion was reduced, as it set
    /// its own content transition, and SelectionMark wrote the rule out again by itself.
    @Test("No part sets a content transition of its own: each swaps its symbols through the theme's motion")
    func oneOwner() throws {
        let setters = try Self.ownContentTransitions()
        let others = setters.filter { Self.awaitingMerge.contains($0.path) == false }
        #expect(others.isEmpty, "\(others)")
        let waiting = setters.filter { Self.awaitingMerge.contains($0.path) }
        withKnownIssue("SelectionMark changes on the organisms branches too, so it moves after that merge") {
            #expect(waiting.isEmpty, "\(waiting)")
        }
    }

    /// Where the kit's files, all but the motion owner's, set a content transition, in their code and not their
    /// comments.
    static func ownContentTransitions() throws -> [Setter] {
        try KitSources.files(withExtension: "swift").filter { $0.path != owner }.flatMap { file in
            file.text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().compactMap { index, line in
                let code = line.firstRange(of: "//").map { line[..<$0.lowerBound] } ?? line[...]
                return code.contains(/\bcontentTransition\(/) ? Setter(path: file.path, line: index + 1) : nil
            }
        }
    }

    /// Whether the file at `path`, such as "Molecules/CopyableText.swift", swaps its symbols through the theme's
    /// motion and sets no content transition of its own.
    static func swapsThroughTheOwner(_ path: String) throws -> Bool {
        let file = try #require(try KitSources.files(withExtension: "swift").first { $0.path == path })
        let usesOwner = KitSources.code(of: file.text).contains(".motionSymbolSwap()")
        return try usesOwner && ownContentTransitions().contains { $0.path == path } == false
    }
}
