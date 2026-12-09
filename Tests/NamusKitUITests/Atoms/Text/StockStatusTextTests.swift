import Testing
@testable import NamusKitUI

struct StockStatusTextTests {
    @Test("Each status says what it is, and a limited stock with none left says it's out", arguments: [
        (StockStatus.inStock, StockPhrase.inStock),
        (.limited(remaining: 3), .onlyLeft(3)),
        (.limited(remaining: 1), .onlyLeft(1)),
        (.limited(remaining: 0), .outOfStock),
        (.limited(remaining: -2), .outOfStock),
        (.outOfStock, .outOfStock),
        (.unavailableHere, .unavailableHere)
    ])
    func phrase(status: StockStatus, phrase: StockPhrase) {
        #expect(StockPhrase(status) == phrase)
    }

    @Test("Each phrase takes its tone's text colour, and where it isn't sold the quieter text colour")
    func colours() {
        let palette = Theme.glass.palette(for: .light)
        #expect(StockPhrase.inStock.color(in: palette) == palette.success.text)
        #expect(StockPhrase.onlyLeft(3).color(in: palette) == palette.warning.text)
        #expect(StockPhrase.outOfStock.color(in: palette) == palette.danger.text)
        #expect(StockPhrase.unavailableHere.color(in: palette) == palette.secondaryText)
    }

    @Test(
        "Every phrase reads as text in every theme and appearance",
        arguments: ThemeFamily.allCases, Appearance.allCases
    )
    func contrast(family: ThemeFamily, appearance: Appearance) {
        let palette = family.theme.palette(for: appearance)
        for phrase in [StockPhrase.inStock, .onlyLeft(2), .outOfStock, .unavailableHere] {
            for surface in TextContrast.neutralSurfaces(of: palette) {
                let ratio = phrase.color(in: palette).contrastRatio(with: surface)
                #expect(TextContrast.requirement(in: appearance).isMet(by: ratio), "\(phrase)")
            }
        }
    }
}
