import Testing

/// Where the kit's sources set a view's content transition, read as text, since the Mac draws no animation off screen:
/// the theme's motion (`motionSymbolSwap()`) is the one place a symbol swap is decided, and any other file that sets a
/// content transition decides one of its own. The kit-wide rule and a part's check of its own file both read it here.
enum ContentTransitionSources {
    /// The motion owner's file, the one place a content transition is set.
    static let owner = "Atoms/Styles/View+MotionSymbolSwap.swift"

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
