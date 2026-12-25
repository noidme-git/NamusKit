import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// Where a badge's symbol is drawn against the badge's frame and its words. A symbol can draw past the box its font
/// gives it, as the phone's handset does at its left and the identity's shield at its right, so a badge with one of
/// those symbols, of any kind, keeps room where that side meets the badge's edge, and draws every other symbol just as
/// the bare symbol draws.
extension VerificationBadgeTests {
    /// The app's own kinds with the two symbols that draw past their box. Their words are one letter, narrower than
    /// the symbol, so where the words go under the symbol, the symbol, not the words, meets both of the badge's sides.
    static let customKindsDrawingPast: [VerificationKind] = [
        .custom(id: "line", title: Text(verbatim: "A"), systemImage: "phone.fill.badge.checkmark"),
        .custom(id: "person", title: Text(verbatim: "A"), systemImage: "person.badge.shield.checkmark.fill")
    ]

    /// The phone kind's handset was drawn past the badge's frame by about a point and a half, alone or beside its
    /// words, in every language; the identity kind's shield was too, alone, and beside its words in right-to-left.
    /// Then the room was the kind's, so an app's own kind with either symbol still drew past the frame.
    @Test(
        "Each symbol stays inside its badge, of the kit's kinds or the app's, alone or beside its words, either way",
        arguments: ScriptRenderingTests.textSizes, ComponentDirection.directions
    )
    func symbolsInsideTheBadge(textSize: DynamicTypeSize, direction: LayoutDirection) throws {
        for kind in Self.builtInKinds + Self.customKindsDrawingPast {
            for showsCaption in [false, true] {
                let badge = VerificationBadge(kind, showsCaption: showsCaption)
                    .environment(\.layoutDirection, direction)
                let drawn = try ScriptDrawing.draw(badge, textSize: textSize)
                let words = showsCaption ? "with" : "without"
                #expect(!drawn.overflows, "\(kind), \(words) its words, \(direction): \(drawn.reach)")
            }
        }
    }

    /// The room a symbol that draws past its box needs is the badge's, for that symbol: the same room in ``Icon``
    /// would change every symbol the kit draws. The bare symbol is the reference, not an icon of it, so room added
    /// inside the icon would show here too.
    @Test(
        "Every other symbol's badge without words draws just as the bare symbol does, in the badge's look",
        arguments: ComponentDirection.directions
    )
    func otherSymbolsDrawnBare(direction: LayoutDirection) throws {
        let others: [VerificationKind] = [
            .photo, .email, .purchase, .seller,
            .custom(id: "background", title: Text(verbatim: "Background checked"), systemImage: "shield")
        ]
        for kind in others {
            let badge = try ScriptDrawing.draw(
                VerificationBadge(kind).environment(\.layoutDirection, direction),
                textSize: .large
            )
            let bare = try ScriptDrawing.draw(
                BareBadgeSymbol(kind: kind).environment(\.layoutDirection, direction),
                textSize: .large
            )
            #expect(!ScriptDrawing.differ(badge, bare), "\(kind), \(direction)")
        }
    }

    /// The identity's shield, drawn past its right side, faces its words in left-to-right, and the phone's handset,
    /// drawn past its left side, faces them in right-to-left. The badge kept the symbol's room on that side too, so
    /// those two set their words further off than every other kind, though the ink there only reaches into the space
    /// before the words.
    @Test("In a row, every symbol sits the theme's small space before its words, with no room added on that side")
    func wordsSetAlikeAfterEverySymbol() throws {
        let cases: [(VerificationKind, LayoutDirection)] = [
            (.identity, .leftToRight), (.phone, .rightToLeft), (.photo, .leftToRight), (.photo, .rightToLeft)
        ]
        for (kind, direction) in cases {
            let badge = try ScriptDrawing.draw(
                VerificationBadge(kind, showsCaption: true).environment(\.layoutDirection, direction),
                textSize: .large
            )
            let set = try ScriptDrawing.draw(
                SymbolBesideWords(kind: kind).environment(\.layoutDirection, direction),
                textSize: .large
            )
            #expect(!ScriptDrawing.differ(badge, set), "\(kind), \(direction)")
        }
    }
}

/// A badge's symbol as SwiftUI draws it with nothing around it: the bare image, in the badge's font and the accent's
/// text colour.
private struct BareBadgeSymbol: View {
    let kind: VerificationKind

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Image(systemName: kind.badgeSymbol)
            .font(VerificationBadge.look.font(in: theme.typography))
            .foregroundStyle(theme.palette[.accent].text)
    }
}

/// A badge's symbol and words in a row, with nothing between them but the theme's small space: the bare symbol, then
/// the words with their room for a script's marks.
private struct SymbolBesideWords: View {
    let kind: VerificationKind

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(spacing: theme.spacing.xSmall) {
            BareBadgeSymbol(kind: kind)
            kind.badgeTitle
                .textMarkRoom()
        }
        .textLook(VerificationBadge.look)
    }
}
