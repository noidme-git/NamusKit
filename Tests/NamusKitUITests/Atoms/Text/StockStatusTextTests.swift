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
        (.unavailableHere, .unavailableHere),
        (.comingSoon(on: nil), .comingSoon(nil)),
        (.comingSoon(on: StockStatusTests.day), .comingSoon(StockStatusTests.day)),
        (.preOrder(shipsOn: nil), .preOrder(nil)),
        (.preOrder(shipsOn: StockStatusTests.day), .preOrder(StockStatusTests.day))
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

    @Test("What is still to come takes the quieter text colour, never the warning's: neither is urgent")
    func stillToComeColours() {
        let palette = Theme.glass.palette(for: .light)
        for phrase in [StockPhrase.comingSoon(nil), .comingSoon(StockStatusTests.day), .preOrder(nil)] {
            #expect(phrase.color(in: palette) == palette.secondaryText, "\(phrase)")
            #expect(phrase.color(in: palette) != palette.warning.text, "\(phrase)")
        }
    }

    @Test(
        "Every phrase reads as text in every theme and appearance",
        arguments: Theme.Family.allCases, Appearance.allCases
    )
    func contrast(family: Theme.Family, appearance: Appearance) {
        let check = ContrastCases.Case(palette: family.theme.palette(for: appearance), appearance: appearance, name: "")
        let phrases = [
            StockPhrase.inStock, .onlyLeft(2), .outOfStock, .unavailableHere, .comingSoon(nil), .preOrder(nil)
        ]
        for phrase in phrases {
            for surface in check.surfaces {
                let ratio = phrase.color(in: check.palette).contrastRatio(with: surface)
                #expect(check.text.isMet(by: ratio), "\(phrase)")
            }
        }
    }
}
