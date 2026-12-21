import SwiftUI
import Testing
@testable import NamusKitUI

/// Where a badge's symbol is drawn against the badge's frame. A symbol can draw past the box its font gives it, as the
/// phone kind's handset does at its left and the identity kind's shield at its right, so the badge keeps room at that
/// side for those kinds alone, and draws every other kind's symbol just as an icon of it draws.
extension VerificationBadgeTests {
    /// The phone kind's handset was drawn past the badge's frame by about a point and a half, alone or beside its
    /// words, in every language; the identity kind's shield was too, alone, and beside its words in right-to-left.
    @Test(
        "Each kind's symbol stays inside its badge, alone or beside its words, in either direction",
        arguments: ScriptRenderingTests.textSizes, ComponentDirection.directions
    )
    func symbolsInsideTheBadge(textSize: DynamicTypeSize, direction: LayoutDirection) throws {
        for kind in Self.builtInKinds {
            for showsCaption in [false, true] {
                let badge = VerificationBadge(kind, showsCaption: showsCaption)
                    .environment(\.layoutDirection, direction)
                let drawn = try ScriptDrawing.draw(badge, textSize: textSize)
                #expect(!drawn.overflows, "\(kind), \(showsCaption ? "with" : "without") its words, \(direction)")
            }
        }
    }

    /// The room a symbol that draws past its box needs is its badge's, for that kind: the same room in the icon would
    /// change every symbol the kit draws.
    @Test(
        "Every other kind's badge without words draws its symbol just as an icon of it draws, with nothing added",
        arguments: ComponentDirection.directions
    )
    func otherSymbolsDrawnAsIcons(direction: LayoutDirection) throws {
        let others: [VerificationKind] = [
            .photo, .email, .purchase, .seller,
            .custom(id: "background", title: Text(verbatim: "Background checked"), systemImage: "shield")
        ]
        for kind in others {
            let badge = try ScriptDrawing.draw(
                VerificationBadge(kind).environment(\.layoutDirection, direction),
                textSize: .large
            )
            // The badge's symbol: an icon in the accent, the size of its footnote words.
            let icon = try ScriptDrawing.draw(
                Icon(systemImage: kind.badgeSymbol, coloring: .accent)
                    .textLook(TextLook(.tag, textStyle: .footnote, coloring: .secondary))
                    .environment(\.layoutDirection, direction),
                textSize: .large
            )
            #expect(!ScriptDrawing.differ(badge, icon), "\(kind), \(direction)")
        }
    }
}
