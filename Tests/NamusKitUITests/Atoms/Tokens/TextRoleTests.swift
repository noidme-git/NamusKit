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
        (.danger, .subheadline),
        (.label, .body),
        (.tag, .subheadline),
        (.display, .title)
    ])
    func textStyle(role: TextRole, style: Font.TextStyle) {
        #expect(role.look.textStyle == style)
    }

    @Test("Titles, emphasis, prices and labels are semibold, tags medium, display heavy; the rest keep their style's")
    func weights() {
        let semibold: Set<TextRole> = [.title, .emphasis, .price, .label]
        for role in TextRole.allCases {
            let expected: Font.Weight? = switch role {
            case .tag: .medium
            case .display: .heavy
            default: semibold.contains(role) ? .semibold : nil
            }
            #expect(Typography.standard.weight(for: role) == expected, "\(role)")
            #expect(role.standardWeight == expected, "\(role)")
        }
    }

    @Test("A brand's type changes a role's weight and keeps the others'")
    func brandWeights() {
        let typography = Typography(design: .rounded, weights: [.label: .bold, .headline: .regular])
        #expect(typography.weight(for: .label) == .bold)
        #expect(typography.weight(for: .headline) == .regular)
        #expect(typography.weight(for: .title) == .semibold)
        #expect(typography.weight(for: .body) == nil)
        #expect(typography != Typography(design: .rounded))
        #expect(Typography(fontFamily: "Inter", weights: [.tag: .semibold]).weight(for: .tag) == .semibold)
        let theme = Theme(brand: Brand(accent: 0x6B4FD8, typography: typography))
        #expect(TextRole.label.look.font(in: theme.typography) == typography.font(.body).weight(.bold))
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
        case .title, .headline, .body, .emphasis, .price, .label, .tag, .display: palette.primaryText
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
