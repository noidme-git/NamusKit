import Testing
@testable import NamusCheck

/// Marks (spec 8.6): a mark at every boundary, N0901 with the span of the type alone, and none anywhere else,
/// N0902 with the span of the mark.
struct MarkTests {
    @Test func aRecordFieldWithNoMarkIsN0901AtItsType() {
        let files = withCorpus(["people.nms": "type Contact {\n  name: string?\n}\n"])
        #expect(firstError(files) == "N0901 people.nms 2:9")
    }

    @Test func theSpanOfAMissingMarkLeavesOutTheRefinement() {
        let files = withCorpus([
            "Order.nms": "screen Order() {\n  state quantity: integer in 1...20 = 1\n\n  body {\n    Text(\"Order\")\n"
                + "  }\n}\n"
        ])
        let first = checked(files).firstError
        #expect(first.map(written) == "N0901 Order.nms 2:19")
        #expect(first.flatMap { if case .span(let span)? = $0.location { span.end - span.start } else { nil } } == 7)
    }

    @Test func everyParameterAndEveryEndpointResultTakesAMark() {
        let screen = "screen Step(number: integer) {\n  body {\n    Text(\"Step\")\n  }\n}\n"
        let component = "molecule Pill(count: integer) {\n  Text(\"Pill\")\n}\n"
        let parameter = "endpoint post(id: id) -> integer plain {\n  backend: .api\n  method: .get\n  path: \"x\"\n}\n"
        let result = "endpoint post(id: id plain) -> integer {\n  backend: .api\n  method: .get\n  path: \"x\"\n}\n"
        #expect(firstError(withCorpus(["Step.nms": screen])) == "N0901 Step.nms 1:21")
        #expect(firstError(withCorpus(["Pill.nms": component])) == "N0901 Pill.nms 1:22")
        #expect(firstError(withCorpus(["posts.nms": parameter])) == "N0901 posts.nms 1:19")
        #expect(firstError(withCorpus(["posts.nms": result])) == "N0901 posts.nms 1:32")
    }

    @Test func aManifestStateTakesAMark() {
        let manifest = corpusManifest.replacingOccurrences(
            of: "  theme: \"plain\"\n", with: "  theme: \"plain\"\n\n  state count: integer = 0\n")
        #expect(firstError(withCorpus(["app.nms": manifest])) == "N0901 app.nms 9:16")
    }

    /// State kept between runs is never sensitive (0.1 §6): N0507 at `persist`, found at step 5 (8.12).
    @Test func aSensitiveStateKeptBetweenRunsIsN0507AtPersist() {
        let kept = { (mark: String) in
            corpusManifest.replacingOccurrences(of: "  theme: \"plain\"\n", with: "  theme: \"plain\"\n\n"
                + "  persist state token: string \(mark) = \"\"\n")
        }
        #expect(firstError(withCorpus(["app.nms": kept("sensitive")]))
            == "N0507 app.nms " + position(of: "persist", in: kept("sensitive")))
        #expect(firstError(withCorpus(["app.nms": kept("plain")])) == nil)
    }

    @Test func aMarkOnASourceIsN0902AtTheMark() {
        let feeds = "endpoint posts() -> list<string> plain {\n  backend: .api\n  method: .get\n  path: \"posts\"\n}\n"
        let feed = "screen Feed() {\n  source posts: loadable<list<string>> sensitive = feeds.posts()\n\n  body {\n"
            + "    Text(\"Feed\")\n  }\n}\n"
        let first = checked(withCorpus(["feeds.nms": feeds, "Feed.nms": feed])).firstError
        #expect(first.map(written) == "N0902 Feed.nms 2:40")
        #expect(first?.found == "sensitive")
    }

    @Test func theModelKeepsEachMark() {
        let files = withCorpus(["people.nms": "type Contact {\n  name: string sensitive\n  age: integer plain\n}\n"])
        let marks = checked(files).model.marks.values
        #expect(marks.filter { $0 == .sensitive }.count == 1)
        #expect(marks.filter { $0 == .plain }.count == 1)
    }
}
