import Testing
@testable import NamusCheck

/// Constructs of chapter 10 that a revision of M1 names but doesn't define (10.2, 10.4): each is N1901 at the place
/// its row of the table of later constructs gives.
struct LaterConstructTests {
    /// The screen `Tagged`, with a parameter `tag` and a body of `body`.
    private func tagged(_ body: String) -> String {
        "screen Tagged(tag: string plain) {\n  body {\n" + body + "  }\n}\n"
    }

    /// The first error of the corpus project with `Tagged` holding a body of `body`.
    private func firstError(_ body: String) -> String? {
        NamusCheckTests.firstError(withCorpus(["Tagged.nms": tagged(body)]))
    }

    @Test func aRefinementOnAParameterIsD23AtItsWord() {
        let page = "screen Page(number: integer in 1...99 plain) {\n  body {\n    Text(\"{number}\")\n  }\n}\n"
        let diagnostic = checked(withCorpus(["Page.nms": page])).firstError
        #expect(diagnostic.map(written) == "N1901 Page.nms " + position(of: "in 1", in: page))
        if case .span(let span)? = diagnostic?.location { #expect(span.end - span.start == 2) }
    }

    @Test func aListLiteralThatWouldBePartOfAFormulaIsD38AtItsBracket() {
        let contains = "    if contains([\"new\", \"sale\"], tag) {\n      Text(\"Tagged\")\n    }\n"
        #expect(firstError(contains) == "N1901 Tagged.nms " + position(of: "[", in: tagged(contains)))
        let loop = "    VStack {\n      for word in [\"new\", \"sale\"] key word {\n        Text(word)\n      }\n"
            + "    }\n"
        #expect(firstError(loop) == "N1901 Tagged.nms " + position(of: "[", in: tagged(loop)))
        let constant = "    Text(tag)\n      .padding(.small, edges: [.top, .bottom])\n"
        #expect(firstError(constant) == nil)
    }
}
