import Foundation
import NamusKitModeration
import Testing

/// The words detectors: listed words matched on the folded text by token, phrase, prefix or skeleton, each finding
/// with its entry's class or its detector's, and reserved names matched as whole words.
struct TextScreenWordsTests {
    static func screen(_ entries: [TextScreen.Entry]) throws -> TextScreen {
        try TextScreen(
            detectors: [.words(id: "words", class: "listed", lists: ["words.en"])], lists: ["words.en": entries]
        )
    }

    @Test("A token matches a whole word, folded as search folds it")
    func token() throws {
        let screen = try Self.screen([TextScreen.Entry("cafe", mode: .token)])
        #expect(screen.found(in: "Meet at the CAFÉ.") == [Found("words", "listed", "CAFÉ")])
        #expect(screen.found(in: "cafeteria and cafe2").isEmpty)
    }

    @Test("A phrase matches its words in order, whatever separates them")
    func phrase() throws {
        let screen = try Self.screen([TextScreen.Entry("easy money", mode: .phrase)])
        #expect(screen.found(in: "Easy, money now") == [Found("words", "listed", "Easy, money")])
        #expect(screen.found(in: "easy and money").isEmpty)
        #expect(screen.found(in: "money easy").isEmpty)
    }

    @Test("A prefix matches every word it starts, for the word's inflections")
    func prefix() throws {
        let screen = try Self.screen([TextScreen.Entry("lotter", mode: .prefix)])
        #expect(screen.found(in: "Lottery lotteries lotter") == [
            Found("words", "listed", "Lottery"),
            Found("words", "listed", "lotteries"),
            Found("words", "listed", "lotter")
        ])
        #expect(screen.found(in: "plotter lott").isEmpty)
    }

    @Test("A skeleton matches a word spelled with its letters repeated", arguments: [
        "sweet", "swet", "SWEEEET", "sswweett"
    ])
    func skeleton(_ spelling: String) throws {
        let screen = try Self.screen([TextScreen.Entry("sweeet", mode: .skeleton)])
        #expect(screen.found(in: "so \(spelling) here") == [Found("words", "listed", spelling)])
    }

    @Test("A skeleton doesn't match a word with other letters")
    func skeletonMiss() throws {
        let screen = try Self.screen([TextScreen.Entry("sweet", mode: .skeleton)])
        #expect(screen.found(in: "sweat swe sweets").isEmpty)
    }

    @Test("A plain entry is a token")
    func plainEntryIsAToken() throws {
        let screen = try Self.screen(["cafe"])
        #expect(screen.found(in: "cafe cafes") == [Found("words", "listed", "cafe")])
    }

    @Test("An entry's own class is carried to its finding, and the detector's class to the rest")
    func classes() throws {
        let screen = try Self.screen([
            TextScreen.Entry("lottery", class: "scam"), TextScreen.Entry("prize", class: nil, mode: .prefix)
        ])
        #expect(screen.found(in: "lottery prizes") == [
            Found("words", "scam", "lottery"), Found("words", "listed", "prizes")
        ])
    }

    @Test("Words match in any script, as folded: Devanagari typed either way")
    func otherScripts() throws {
        let screen = try Self.screen([TextScreen.Entry("\u{0939}\u{093F}\u{0902}\u{0926}\u{0940}", mode: .token)])
        let typed = "\u{0939}\u{093F}\u{0928}\u{094D}\u{0926}\u{0940}"
        #expect(screen.found(in: "\(typed) \u{0938}\u{0947}") == [Found("words", "listed", typed)])
    }

    @Test("One word found by two entries is one finding for each class")
    func oneFindingForEachClass() throws {
        let screen = try Self.screen([
            TextScreen.Entry("lottery", mode: .token), TextScreen.Entry("lott", mode: .prefix),
            TextScreen.Entry("lottery", class: "scam", mode: .skeleton)
        ])
        #expect(screen.found(in: "lottery") == [
            Found("words", "listed", "lottery"), Found("words", "scam", "lottery")
        ])
    }

    @Test("A reserved name matches whole words only, in any case or width")
    func reservedNames() throws {
        let screen = try TextScreen(
            detectors: [.reservedNames(id: "reserved", class: "reserved-name", lists: ["names"])],
            lists: ["names": ["official"]]
        )
        #expect(screen.found(in: "The ＯＦＦＩＣＩＡＬ shop") == [Found("reserved", "reserved-name", "ＯＦＦＩＣＩＡＬ")])
        #expect(screen.found(in: "officially unofficial").isEmpty)
    }
}
