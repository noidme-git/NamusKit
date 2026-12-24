import Testing

/// Where the kit's sources set a view's content transition, read as text, since the Mac draws no animation off screen:
/// the theme's motion (`motionSymbolSwap()`, `motionNumberChange(_:rolls:)`) is the one place a symbol swap or a number
/// change is decided, and any other file that sets a content transition decides one of its own. The kit-wide rule and
/// a part's check of its own file both read it here.
package enum ContentTransitionSources {
    /// The motion owner's file, the one place a content transition is set.
    package static let owner = "Atoms/Styles/View+MotionSymbolSwap.swift"

    /// Where a file sets a content transition of its own.
    package struct Setter: CustomStringConvertible {
        /// The file, under the kit's sources, such as "Molecules/CopyableText.swift".
        package let path: String
        /// The line, counted from 1.
        package let line: Int

        package var description: String {
            "\(path):\(line)"
        }
    }

    /// Where the kit's files, all but the motion owner's, set a content transition, in their code and not their
    /// comments.
    package static func ownContentTransitions() throws -> [Setter] {
        try KitSources.files(withExtension: "swift").filter { $0.path != owner }.flatMap { file in
            file.text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().compactMap { index, line in
                let code = line.firstRange(of: "//").map { line[..<$0.lowerBound] } ?? line[...]
                return code.contains(/\bcontentTransition\(/) ? Setter(path: file.path, line: index + 1) : nil
            }
        }
    }

    /// Whether the file at `path`, such as "Molecules/CopyableText.swift", swaps its symbols through the theme's
    /// motion and sets no content transition of its own.
    package static func swapsThroughTheOwner(_ path: String) throws -> Bool {
        try changesThroughTheOwner(path, calling: ".motionSymbolSwap()")
    }

    /// Whether the file at `path`, such as "Molecules/Text/PriceText.swift", changes its numbers through the theme's
    /// motion (`motionNumberChange(_:rolls:)`) and sets no content transition of its own.
    package static func changesNumbersThroughTheOwner(_ path: String) throws -> Bool {
        try changesThroughTheOwner(path, calling: ".motionNumberChange(")
    }

    /// Whether the file at `path` calls the motion owner's `call` in its code and sets no content transition of its
    /// own.
    private static func changesThroughTheOwner(_ path: String, calling call: String) throws -> Bool {
        let file = try #require(try KitSources.files(withExtension: "swift").first { $0.path == path })
        let usesOwner = KitSources.code(of: file.text).contains(call)
        return try usesOwner && ownContentTransitions().contains { $0.path == path } == false
    }
}
