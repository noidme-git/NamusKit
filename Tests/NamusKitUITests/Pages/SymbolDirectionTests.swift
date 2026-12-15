import Foundation
import Testing
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// An SF Symbol named for a side, such as `chevron.right`, points the same way in every language, while its variant
/// named for a direction, `chevron.forward`, turns with the reading direction, as the HIG asks of an icon that shows
/// forward or backward motion. The symbols the kit names, in its code, previews and doc examples alike, are read here
/// against the system's own, so a side is named only where no variant turns.
struct SymbolDirectionTests {
    /// The folders whose symbols are read: the atoms, the molecules and the gallery's samples, for now. The organisms
    /// join once their branches have merged.
    static let checkedFolders: Set<String> = ["Atoms", "Molecules", "Pages"]

    /// The files whose symbols wait for the organisms branches to merge, since those branches change the files too: a
    /// known issue, so the test fails once none of them names a side, and the list goes with the last fix.
    static let awaitingMerge: Set<String> = ["Atoms/Icon.swift", "Atoms/Styles/CaptionLabelStyle.swift"]

    /// A symbol a file names for a side, where the system has a variant that turns.
    struct Finding: CustomStringConvertible {
        /// The file, under the kit's sources, such as "Atoms/Icon.swift".
        let path: String
        /// The line, counted from 1.
        let line: Int
        /// The symbol the file names.
        let symbol: String
        /// The variant that turns.
        let turning: String

        var description: String {
            "\(path):\(line) names \(symbol), not \(turning)"
        }
    }

    /// `symbol` with each part that names a side turned into the direction that side is in left-to-right languages,
    /// `left` into `backward` and `right` into `forward`; nil when no part names a side.
    static func turning(_ symbol: String) -> String? {
        let parts = symbol.split(separator: ".").map { part in
            switch part {
            case "left": "backward"
            case "right": "forward"
            default: String(part)
            }
        }
        let turned = parts.joined(separator: ".")
        return turned == symbol ? nil : turned
    }

    /// Whether the system has a symbol named `name`.
    static func systemHasSymbol(_ name: String) -> Bool {
        #if os(macOS)
        NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
        #else
        UIImage(systemName: name) != nil
        #endif
    }

    /// The symbols the files in ``checkedFolders`` name for a side where the system has a variant that turns: every
    /// quoted name of dotted lower-case parts, in code and doc comments alike.
    static func findings() throws -> [Finding] {
        let quotedName = /"([a-z0-9]+(?:\.[a-z0-9]+)+)"/
        let files = try KitSources.files(withExtension: "swift").filter { file in
            checkedFolders.contains(String(file.path.prefix { $0 != "/" }))
        }
        return files.flatMap { file in
            file.text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().flatMap { index, line in
                line.matches(of: quotedName).compactMap { match -> Finding? in
                    let symbol = String(match.output.1)
                    guard let turned = turning(symbol), systemHasSymbol(turned) else { return nil }
                    return Finding(path: file.path, line: index + 1, symbol: symbol, turning: turned)
                }
            }
        }
    }

    /// The swipe's reply arrow, its doc examples' and the gallery's, the gallery's forwarded label and its disclosure
    /// chevron each pointed one way in every language: nothing read the kit's symbols against the ones that turn.
    @Test("Every symbol an atom, a molecule or a sample names for a side is one with no variant that turns")
    func symbolsTurnWithTheReadingDirection() throws {
        try #require(Self.systemHasSymbol("chevron.forward"), "the system's symbols are read")
        try #require(Self.turning("arrowshape.turn.up.left") == "arrowshape.turn.up.backward")
        let findings = try Self.findings()
        let others = findings.filter { Self.awaitingMerge.contains($0.path) == false }
        #expect(others.isEmpty, "\(others.map(\.description))")
        let waiting = findings.filter { Self.awaitingMerge.contains($0.path) }
        withKnownIssue("These files change on the organisms branches too, so their symbols wait for that merge") {
            #expect(waiting.isEmpty, "\(waiting.map(\.description))")
        }
    }
}
