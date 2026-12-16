import Foundation
import Testing
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// An SF Symbol named for a side, such as `chevron.right`, points the same way in every language, while its variant
/// named for a direction, `chevron.forward`, or for an edge, `sidebar.leading`, turns with the reading direction, as
/// the HIG asks of an icon that shows forward or backward motion. The symbols the kit names, in its code, previews, doc
/// examples and articles alike, are read here against the system's own, so a side is named only where no variant
/// turns, or on purpose, with why.
struct SymbolDirectionTests {
    /// The folders whose Swift files are read: the atoms, the molecules and the gallery's samples, for now. The
    /// organisms join once their branches have merged.
    static let checkedFolders: Set<String> = ["Atoms", "Molecules", "Pages"]

    /// The DocC catalogue, whose articles are read too.
    static let catalogue = "NamusKitUI.docc"

    /// The files whose symbols wait for the organisms branches to merge, since those branches change the files too: a
    /// known issue, so the test fails once none of them names a side, and the list goes with the last fix.
    static let awaitingMerge: Set<String> = ["Atoms/Icon.swift", "Atoms/Styles/CaptionLabelStyle.swift"]

    /// A symbol a file names.
    struct NamedSymbol: Hashable, CustomStringConvertible {
        /// The file, under the kit's sources, such as "Atoms/Icon.swift".
        let path: String
        /// The symbol, such as "chevron.right".
        let symbol: String

        var description: String {
            "\(path) names \(symbol)"
        }
    }

    /// The symbols a file names for a side on purpose, though a variant turns, each with why: an icon of a real-world
    /// object, which the HIG doesn't flip, or a direction the kit keeps physical. Each must still be one the test
    /// finds, so an entry goes once its file no longer names the symbol, or its side no longer has a variant.
    static let keptSides: [NamedSymbol: String] = [:]

    /// A symbol a file names for a side, where the system has a variant that turns.
    struct Finding: CustomStringConvertible {
        /// The file, under the kit's sources, such as "Atoms/Icon.swift".
        let path: String
        /// The line, counted from 1.
        let line: Int
        /// The symbol the file names.
        let symbol: String
        /// The first variant that turns the system has.
        let turning: String

        /// The file and the symbol, as ``SymbolDirectionTests/keptSides`` lists them.
        var named: NamedSymbol {
            NamedSymbol(path: path, symbol: symbol)
        }

        var description: String {
            "\(path):\(line) names \(symbol), not \(turning)"
        }
    }

    /// The names `symbol` would have with each part that names a side turned with the reading direction, in the order
    /// they're tried: a part that is a side, `left` or `right`, as a direction, `backward` or `forward`, then as an
    /// edge, `leading` or `trailing`; a side inside a part, as in `lefthalf`, as an edge, `leadinghalf`. None when no
    /// part names a side.
    static func turning(_ symbol: String) -> [String] {
        let parts: [[String]] = symbol.split(separator: ".").map { part in
            switch part {
            case "left": ["backward", "leading"]
            case "right": ["forward", "trailing"]
            default: [String(part).replacing("left", with: "leading").replacing("right", with: "trailing")]
            }
        }
        guard let first = parts.first else { return [] }
        let names = parts.dropFirst().reduce(first) { names, options in
            names.flatMap { name in options.map { "\(name).\($0)" } }
        }
        return names.filter { $0 != symbol }
    }

    /// Whether the system has a symbol named `name`.
    static func systemHasSymbol(_ name: String) -> Bool {
        #if os(macOS)
        NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        #else
        UIImage(systemName: name) != nil
        #endif
    }

    /// The files whose symbols are read: the Swift files in ``checkedFolders`` and the articles in ``catalogue``.
    static func checkedFiles() throws -> [KitSources.File] {
        let code = try KitSources.files(withExtension: "swift").filter { file in
            checkedFolders.contains(String(file.path.prefix { $0 != "/" }))
        }
        let articles = try KitSources.files(withExtension: "md").filter { $0.path.hasPrefix("\(catalogue)/") }
        return code + articles
    }

    /// The symbols ``checkedFiles()`` name for a side where the system has a variant that turns: every quoted name of
    /// dotted lower-case parts, in code, doc comments and articles alike.
    static func findings() throws -> [Finding] {
        let quotedName = /"([a-z0-9]+(?:\.[a-z0-9]+)+)"/
        return try checkedFiles().flatMap { file in
            file.text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().flatMap { index, line in
                line.matches(of: quotedName).compactMap { match -> Finding? in
                    let symbol = String(match.output.1)
                    guard let turned = turning(symbol).first(where: systemHasSymbol) else { return nil }
                    return Finding(path: file.path, line: index + 1, symbol: symbol, turning: turned)
                }
            }
        }
    }

    /// The swipe's reply arrow, its doc examples' and the gallery's, the gallery's forwarded label and its disclosure
    /// chevron each pointed one way in every language: nothing read the kit's symbols against the ones that turn.
    @Test("A symbol an atom, a molecule, a sample or an article names for a side has no turning variant, or a reason")
    func symbolsTurnWithTheReadingDirection() throws {
        try #require(Self.systemHasSymbol("chevron.forward"), "the system's symbols are read")
        let read = try Self.checkedFiles().map(\.path)
        #expect(read.contains("\(Self.catalogue)/NamusKitUI.md"), "the articles are read")
        let findings = try Self.findings()
        let unexplained = findings.filter { Self.keptSides[$0.named] == nil }
        let others = unexplained.filter { Self.awaitingMerge.contains($0.path) == false }
        #expect(others.isEmpty, "\(others.map(\.description))")
        for (named, reason) in Self.keptSides {
            #expect(findings.contains { $0.named == named }, "\(named) isn't a finding now: take it off the list")
            #expect(reason.isEmpty == false, "\(named)")
        }
        let waiting = unexplained.filter { Self.awaitingMerge.contains($0.path) }
        withKnownIssue("These files change on the organisms branches too, so their symbols wait for that merge") {
            #expect(waiting.isEmpty, "\(waiting.map(\.description))")
        }
    }

    /// `sidebar.left`, `text.justify.left` and `rectangle.lefthalf.filled` passed, though the system's
    /// `sidebar.leading`, `text.justify.leading` and `rectangle.leadinghalf.filled` turn: a side was tried only as a
    /// whole part, and only as a direction.
    @Test("A side turns into a direction or an edge, as a whole part or inside one")
    func sidesTurnIntoEachVariant() {
        #expect(Self.turning("chevron.right") == ["chevron.forward", "chevron.trailing"])
        #expect(Self.turning("arrowshape.turn.up.left").first == "arrowshape.turn.up.backward")
        #expect(Self.turning("sidebar.left").first(where: Self.systemHasSymbol) == "sidebar.leading")
        #expect(Self.turning("text.justify.left").first(where: Self.systemHasSymbol) == "text.justify.leading")
        #expect(Self.turning("rectangle.lefthalf.filled") == ["rectangle.leadinghalf.filled"])
        #expect(Self.systemHasSymbol("rectangle.leadinghalf.filled"))
        #expect(Self.turning("arrow.left.arrow.right").count == 4, "each side as a direction and as an edge")
        #expect(Self.turning("chevron.up").isEmpty)
    }
}
