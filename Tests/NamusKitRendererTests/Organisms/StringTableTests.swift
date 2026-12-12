import Foundation
import NamusKitLanguage
import Testing
@testable import NamusKitRenderer

/// Words as a build compiles them: a String Catalog compiled into a bundle, its plural forms chosen by the whole
/// number placed, and a plural variable refusing a fraction rather than reading the wrong form.
struct StringTableTests {
    let table = BundleStringTable(bundle: .module)
    let english = Locale(identifier: "en")

    func words(_ key: StringKey, _ arguments: [Value]) -> String? {
        guard let format = table.format(for: key, inTable: "Words", locale: english) else { return nil }
        return WordsFormatter.format(
            format,
            arguments: arguments,
            locale: english,
            maximumLength: 200,
            maximumWidth: 64
        )
    }

    @Test func aPluralChoosesItsFormByTheWholeNumberPlaced() {
        #expect(words("cart.count", [.integer(1)]) == "1 item in the cart")
        #expect(words("cart.count", [.integer(5)]) == "5 items in the cart")
        #expect(words("cart.count", [.number(5)]) == "5 items in the cart")
    }

    @Test func aPluralRefusesAFraction() {
        #expect(words("cart.count", [.number(2.5)]) == nil)
    }

    @Test func aKeyTheCatalogDoesntHoldGivesNothing() {
        #expect(table.format(for: "missing", inTable: "Words", locale: english) == nil)
        #expect(words("greeting", [.string("Ada")]) == "Hello, Ada")
    }
}
