import SwiftUI
import Testing
@testable import NamusKitUI

struct TextRoleTests {
    @Test("Each role is sized by its text style, so it follows Dynamic Type", arguments: [
        (TextRole.title, Font.TextStyle.title2),
        (.headline, .headline),
        (.body, .body),
        (.caption, .caption),
        (.footnote, .footnote),
        (.secondary, .subheadline),
        (.emphasis, .body),
        (.price, .body),
        (.danger, .subheadline)
    ])
    func textStyle(role: TextRole, style: Font.TextStyle) {
        #expect(role.look.textStyle == style)
    }

    @Test("Titles, emphasis and prices are semibold; every other role keeps its style's weight")
    func weights() {
        let heavier: Set<TextRole> = [.title, .emphasis, .price]
        for role in TextRole.allCases {
            #expect(role.look.weight == (heavier.contains(role) ? .semibold : nil), "\(role)")
        }
    }

    @Test("Only a price's digits are all one width")
    func monospacedDigits() {
        #expect(TextRole.allCases.filter(\.look.usesMonospacedDigits) == [.price])
    }

    @Test("A role's font is the theme's own, for a custom family too")
    func fontFollowsTypography() {
        let family = Typography(fontFamily: "Inter")
        #expect(TextRole.body.look.font(in: family) == family.font(.body))
        #expect(TextRole.headline.look.font(in: .standard) == Typography.standard.font(.headline))
        let price = Typography.standard.font(.body).weight(.semibold).monospacedDigit()
        #expect(TextRole.price.look.font(in: .standard) == price)
    }

    @Test("Each role's colour is a palette text colour", arguments: TextRole.allCases)
    func colours(role: TextRole) {
        let palette = Theme.glass.palette(for: .light)
        let expected: SRGBColor = switch role {
        case .title, .headline, .body, .emphasis, .price: palette.primaryText
        case .caption, .footnote, .secondary: palette.secondaryText
        case .danger: palette.danger.text
        }
        #expect(role.look.color(in: palette) == expected)
    }

    @Test(
        "Every role reads as text on every neutral surface, in every theme and appearance",
        arguments: Theme.Family.allCases, Appearance.allCases
    )
    func contrast(family: Theme.Family, appearance: Appearance) throws {
        let palette = family.theme(brand: Brand(accent: 0x6B4FD8, tintsSurfaces: true)).palette(for: appearance)
        try Self.expectRolesRead(in: ContrastCases.Case(palette: palette, appearance: appearance, name: "\(family)"))
    }

    @Test("Every role reads as text in palettes made from accents that are hard to read on")
    func contrastWithHardAccents() throws {
        for check in ContrastCases.cases {
            try Self.expectRolesRead(in: check)
        }
    }

    /// Checks that every role's colour reads as text on every neutral surface of `check`'s palette.
    private static func expectRolesRead(in check: ContrastCases.Case) throws {
        for role in TextRole.allCases {
            let color = try #require(role.look.color(in: check.palette), "\(role) has no colour of its own")
            for surface in check.surfaces {
                #expect(check.text.isMet(by: color.contrastRatio(with: surface)), "\(role) in \(check.name)")
            }
        }
    }
}
