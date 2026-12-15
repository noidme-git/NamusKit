import Testing
@testable import NamusCheck

/// No words through a `string` parameter (spec 8.7.1): an argument whose value can give a string literal is N1208
/// at its value when its parameter reaches a text place, through any chain of calls, and only then.
struct WordsThroughParameterTests {
    /// The component `Tag`, whose root view shows its parameter.
    private let tag = "component Tag(name: string plain) {\n  Text(name)\n}\n"

    @Test func aLiteralGivenToAParameterNoTextPlaceReachesPasses() {
        let check = "component Check(code: string plain) {\n  VStack {\n    if code == \"vip\" {\n"
            + "      Text(\"Member\")\n    }\n  }\n}\n"
        let home = "screen Home() {\n  Check(code: \"vip\")\n}\n"
        #expect(firstError(withCorpus(["Check.nms": check, "Home.nms": home])) == nil)
    }

    @Test func aValueThatCanGiveNoLiteralPasses() {
        let recipe = "screen Recipe(cook: string plain, isNew: bool plain) {\n  VStack {\n    Tag(name: cook)\n"
            + "    Tag(name: isNew ? cook : (cook))\n  }\n}\n"
        #expect(firstError(withCorpus(["Tag.nms": tag, "Recipe.nms": recipe])) == nil)
    }

    /// A parameter given on through a chain of calls reaches what the end of the chain reaches, so the words are
    /// reported where the chain starts, at the value that gives the literal.
    @Test func wordsGivenAlongAChainAreN1208WhereTheChainStarts() {
        let card = "component Card(title: string plain) {\n  Tag(name: title)\n}\n"
        let shelf = "component Shelf(heading: string plain) {\n  Card(title: heading)\n}\n"
        let home = "screen Home() {\n  Shelf(heading: \"Recent\")\n}\n"
        let files = ["Tag.nms": tag, "Card.nms": card, "Shelf.nms": shelf, "Home.nms": home]
        #expect(firstError(withCorpus(files)) == "N1208 Home.nms " + position(of: "\"Recent\"", in: home))
    }

    /// Screens may show one another in a cycle. The walk visits each parameter once, so it ends, and a parameter
    /// on the cycle reaches a text place only when one of the screens shows it.
    @Test func screensThatShowOneAnotherInACycleReachOnlyWhatTheyShow() {
        let first = "screen First(topic: string plain) {\n"
            + "  Button(\"Next\") { on tap { navigate.push(Second(topic: topic)) } }\n}\n"
        func second(title: String) -> String {
            "screen Second(topic: string plain) {\n" + title
                + "  Button(\"Back\") { on tap { navigate.push(First(topic: topic)) } }\n}\n"
        }
        let home = "screen Home() {\n  Button(\"Start\") { on tap { navigate.push(First(topic: \"Tea\")) } }\n}\n"
        #expect(firstError(withCorpus(["First.nms": first, "Second.nms": second(title: ""), "Home.nms": home]))
                == nil)
        let titled = ["First.nms": first, "Second.nms": second(title: "  title: topic\n\n"), "Home.nms": home]
        #expect(firstError(withCorpus(titled)) == "N1208 Home.nms " + position(of: "\"Tea\"", in: home))
    }

    /// A screen's own `on` handler shows a screen too, and an argument given in it is one of the screen's.
    @Test func aScreensOwnHandlerGivesItsArgumentsToo() {
        let page = "screen Page(heading: string plain) {\n  title: heading\n\n  Text(verbatim(\"Page\"))\n}\n"
        let home = "screen Home() {\n  on appear {\n    navigate.push(Page(heading: \"Welcome\"))\n  }\n\n"
            + "  Text(verbatim(\"Home\"))\n}\n"
        #expect(firstError(withCorpus(["Page.nms": page, "Home.nms": home]))
                == "N1208 Home.nms " + position(of: "\"Welcome\"", in: home))
    }
}
