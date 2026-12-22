import Foundation
import Testing
@testable import NamusKitUI

struct SearchQueryTests {
    static let locale = Locale(identifier: "en_IN")

    @Test("What's typed is split into its words, without case, accents or widths; spaces alone search for nothing")
    func words() {
        #expect(SearchQuery("  Tamil  Nadu ", locale: Self.locale).words == ["tamil", "nadu"])
        #expect(SearchQuery("Marāthi", locale: Self.locale).words == ["marathi"])
        #expect(SearchQuery("ＴＡＭ", locale: Self.locale).words == ["tam"], "full-width letters fold to their own")
        #expect(!SearchQuery(" \n ", locale: Self.locale).isSearching)
        #expect(SearchQuery("a", locale: Self.locale).isSearching)
    }

    @Test("A thing is found when its words hold every word typed, each in any of them; anything while nothing is typed")
    func finds() {
        let terms = ["Tamil", "தமிழ்"]
        #expect(SearchQuery("tam", locale: Self.locale).finds(terms))
        #expect(SearchQuery("தமி", locale: Self.locale).finds(terms))
        #expect(SearchQuery("हिन्", locale: Self.locale).finds(["हिन्दी"]), "typed part-way through a joined letter")
        #expect(SearchQuery("mil ta", locale: Self.locale).finds(terms), "the words in any order")
        #expect(!SearchQuery("tamil nadu", locale: Self.locale).finds(terms), "every word must be found")
        #expect(SearchQuery("", locale: Self.locale).finds([]), "nothing typed finds everything")
        #expect(!SearchQuery("a", locale: Self.locale).finds([]), "no words of its own: found by no search")
        #expect(SearchQuery("Ra", locale: Self.locale).finds(["Marāthi"]), "an accent in its words doesn't hide it")
    }

    @Test("What keyboards type differently for one word finds it, as the search index matches it")
    func findsWhatKeyboardsTypeDifferently() {
        #expect(SearchQuery("हिंदी", locale: Self.locale).finds(["हिन्दी"]), "an anusvara for a nasal with a virama")
        #expect(SearchQuery("हिन्दी", locale: Self.locale).finds(["हिंदी"]), "a nasal with a virama for an anusvara")
        #expect(SearchQuery("चांद", locale: Self.locale).finds(["चाँद"]), "an anusvara for a chandrabindu")
        #expect(SearchQuery("जिंदगी", locale: Self.locale).finds(["ज़िंदगी"]), "a letter without its nukta")
        #expect(SearchQuery("2024", locale: Self.locale).finds(["२०२४"]), "digits in another script")
        #expect(SearchQuery("हिन", locale: Self.locale).finds(["हिन्दी"]), "typed before the virama that joins it")
        #expect(SearchQuery("हिं", locale: Self.locale).finds(["हिन्दी"]), "the joined letter typed as an anusvara")
        #expect(!SearchQuery("हिन्दु", locale: Self.locale).finds(["हिन्दी"]), "a different word stays apart")
    }
}
