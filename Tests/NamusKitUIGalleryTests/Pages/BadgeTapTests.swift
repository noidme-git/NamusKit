import NamusKitUITesting
import Testing

/// Who takes a tap on a badge, by where it sits. A badge is a mark that stays part of whatever label holds it: inside a
/// button's label, or a row used as one, a tap on it runs the button. The code that lays a badge over a control as an
/// overlay, outside the control's label, makes that overlay pass taps through, so a tap on it is the control's. Badge
/// itself never decides.
///
/// Hit testing doesn't show off screen. Drawn off screen, in a window or not, a click on the Mac runs no button, and
/// the hosting view's `hitTest(_:)` answers alike whether SwiftUI would take the tap or not; a click reaches a button
/// only in a key window on the screen with the main run loop turning, which this suite, drawing off screen and in
/// parallel, doesn't do. So, as with content transitions, the rule is read where the kit's sources decide it: in the
/// innermost block that draws each badge, in its code and not its comments or strings.
struct BadgeTapTests {
    /// The kit's files that lay a badge over a control, outside the control's label: the icon button's badge, which the
    /// filter bar's filters button and the jump button's count are, and a swipe action's allowance.
    static let overControls: Set<String> = [
        "Molecules/IconButton+Badge.swift",
        "Organisms/SwipeActionBar+Button.swift"
    ]

    /// A badge the kit's sources draw: where, and whether the innermost block that draws it passes its taps through.
    struct Placement: CustomStringConvertible {
        /// The file, under the kit's sources.
        let path: String
        /// The line in the file's code, counted from 1.
        let line: Int
        /// Whether the block that draws it stops it taking taps.
        let passesTaps: Bool

        var description: String {
            "\(path):\(line)"
        }
    }

    /// Badge passed its taps through itself, so a badge in a button's label took none: in a plain button whose label
    /// is a ListRow with a trailing Badge, a tap on the badge ran nothing, unless something under it took taps.
    @Test("A badge never passes its taps through itself, so inside a button's label a tap on it runs the button")
    func badgeKeepsItsTaps() throws {
        let files = try KitSources.files(withExtension: "swift")
        for path in ["Molecules/Badge.swift", "Organisms/SwipeActionBar+Quota.swift"] {
            let file = try #require(files.first { $0.path == path })
            #expect(!KitSources.code(of: file.text).contains("allowsHitTesting("), "\(path)")
        }
    }

    /// A badge over a control's corner took the tap and ran nothing: FilterBar's count, a swipe action's allowance and
    /// the jump button's count, before the first and the last moved onto the icon button's badge.
    @Test("Each badge laid over a control passes taps to the control, and every other badge keeps them for its label")
    func placementsDecide() throws {
        let placements = try Self.placements()
        let overControls = placements.filter { Self.overControls.contains($0.path) }
        #expect(Set(overControls.map(\.path)) == Self.overControls, "each of those files draws its badge")
        let keeping = overControls.filter { !$0.passesTaps }
        #expect(keeping.isEmpty, "over a control, a badge that takes the tap: \(keeping)")
        let passing = placements.filter { !Self.overControls.contains($0.path) && $0.passesTaps }
        #expect(passing.isEmpty, "in a label, a badge that passes the tap: \(passing)")
    }

    /// Every badge the kit's sources draw: each call to the molecule, or to a swipe action bar's allowance, which draws
    /// one.
    static func placements() throws -> [Placement] {
        try KitSources.files(withExtension: "swift").flatMap { file in
            let code = KitSources.code(of: file.text)
            return code.matches(of: /\b(?:Badge|SwipeActionQuotaBadge)\(/).map { match in
                let line = code[..<match.range.lowerBound].count { $0 == "\n" } + 1
                let block = innermostBlock(around: match.range.lowerBound, in: code)
                return Placement(path: file.path, line: line, passesTaps: block.contains("allowsHitTesting(false)"))
            }
        }
    }

    /// What the innermost braces around `position` in `code` hold, or the whole code where none are.
    static func innermostBlock(around position: String.Index, in code: String) -> Substring {
        var open = position
        var depth = 0
        while open > code.startIndex {
            open = code.index(before: open)
            if code[open] == "}" {
                depth += 1
            } else if code[open] == "{" {
                if depth == 0 {
                    break
                }
                depth -= 1
            }
        }
        var close = position
        depth = 0
        while close < code.endIndex {
            if code[close] == "{" {
                depth += 1
            } else if code[close] == "}" {
                if depth == 0 {
                    break
                }
                depth -= 1
            }
            close = code.index(after: close)
        }
        return code[open..<close]
    }
}
