import Foundation
import Testing
@testable import NamusKitSearch

/// What a search finds, in what order, a page at a time.
struct SearchIndexTests {
    // MARK: - Finding

    @Test func aDocumentIsFoundByTheStartOfItsWords() async throws {
        let index = try await SearchIndex.holding([
            message("gate", "Meet at the north gate"),
            message("snack", "Bring snacks")
        ])
        #expect(try await index.ids(for: "gat") == ["gate"])
        #expect(try await index.ids(for: "nor ga") == ["gate"])
        #expect(try await index.ids(for: "snack") == ["snack"])
        // Not the middle of a word.
        #expect(try await index.ids(for: "ate").isEmpty)
        #expect(try await index.ids(for: "nacks").isEmpty)
    }

    @Test func everyWordMustMatchInAnyOrder() async throws {
        let index = try await SearchIndex.holding([
            message("north", "the north gate"),
            message("south", "the south gate")
        ])
        #expect(try await index.ids(for: "gate north") == ["north"])
        #expect(try await index.ids(for: "gate east").isEmpty)
    }

    @Test func wordsMatchAcrossTheFields() async throws {
        let index = try await SearchIndex.holding([
            message("m1", "see you at the gate", title: "Family", keywords: ["Alice"]),
            message("m2", "see you at the gate", title: "Work", keywords: ["Bob"])
        ])
        #expect(try await index.ids(for: "alice gate") == ["m1"])
        #expect(try await index.ids(for: "family gate") == ["m1"])
        #expect(try await index.ids(for: "bob family").isEmpty)
    }

    @Test func caseAndAccentsDontMatter() async throws {
        let index = try await SearchIndex.holding([message("cafe", "Un Café crème à Paris")])
        #expect(try await index.ids(for: "CAFE creme") == ["cafe"])
        #expect(try await index.ids(for: "café") == ["cafe"])
    }

    @Test func indianScriptsAreFoundHoweverTheyWereTyped() async throws {
        let index = try await SearchIndex.holding([
            message("hindi", "कल हिन्दी में मिलते हैं, ज़िंदगी २०२४"),
            message("tamil", "நாளை வருவேன், க\u{0BC6}\u{0BBE}ண்டு வா"),
            message("telugu", "రేపు నమస్\u{200C}కారం చెప్పు")
        ])
        #expect(try await index.ids(for: "हिंदी") == ["hindi"])
        #expect(try await index.ids(for: "मि") == ["hindi"])
        #expect(try await index.ids(for: "जिंदगी") == ["hindi"])
        #expect(try await index.ids(for: "2024") == ["hindi"])
        #expect(try await index.ids(for: "கொண்டு") == ["tamil"])
        #expect(try await index.ids(for: "நாளை") == ["tamil"])
        #expect(try await index.ids(for: "నమస్కారం") == ["telugu"])
        #expect(try await index.ids(for: "చెప్") == ["telugu"])
    }

    @Test(arguments: ["हि", "हिन", "हिन्", "हिन्द", "हिन्दी", "हिं", "हिंदी"])
    func aHindiWordIsFoundAtEveryKeystroke(typed: String) async throws {
        let index = try await SearchIndex.holding([message("hindi", "कल हिन्दी में मिलते हैं")])
        #expect(try await index.ids(for: SearchQuery(typed)) == ["hindi"])
    }

    @Test func formattingInsideAWordKeepsItWhole() async throws {
        let index = try await SearchIndex.holding([
            message("hyphen", "Read the infor\u{AD}mation sheet"),
            message("joiner", "a book\u{2060}case for the hall")
        ])
        #expect(try await index.ids(for: "information") == ["hyphen"])
        #expect(try await index.ids(for: "bookcase") == ["joiner"])
    }

    @Test func emojiAreFoundHoweverTheyWereTyped() async throws {
        let index = try await SearchIndex.holding([
            message("party", "Party tonight🎉"),
            message("like", "👍🏽 sounds good"),
            message("love", "❤️"),
            message("family", "👨‍👩‍👧 photo")
        ])
        #expect(try await index.ids(for: "🎉") == ["party"])
        #expect(try await index.ids(for: "tonight🎉") == ["party"])
        #expect(try await index.ids(for: "👍") == ["like"])
        #expect(try await index.ids(for: "👍🏿") == ["like"])
        #expect(try await index.ids(for: "❤") == ["love"])
        #expect(try await index.ids(for: "👨‍👩‍👧") == ["family"])
        #expect(try await index.ids(for: "🚀").isEmpty)
    }

    @Test func scriptsWithoutSpacesAreFoundWithinASentence() async throws {
        let index = try await SearchIndex.holding([
            message("chinese", "我们明天见"),
            message("japanese", "こんにちは、元気ですか")
        ])
        #expect(try await index.ids(for: "明天") == ["chinese"])
        #expect(try await index.ids(for: "元気") == ["japanese"])
        #expect(try await index.ids(for: "天明").isEmpty)
    }

    @Test func quotedWordsMatchWholeAndInARow() async throws {
        let index = try await SearchIndex.holding([
            message("together", "the north gate"),
            message("apart", "the gate to the north"),
            message("longer", "the northern gates")
        ])
        #expect(try await index.ids(for: "\"north gate\"") == ["together"])
        #expect(try await index.ids(for: "“north gate”") == ["together"])
        #expect(Set(try await index.ids(for: "north gate")) == ["together", "apart", "longer"])
    }

    @Test(arguments: [
        "AND", "OR NOT", "NEAR(gate north, 2)", "title:gate", "-gate", "+gate", "^gate", "gate*", "(gate", "gate)",
        "\"", "\"gate", "a\"b\"c\"", "{title body}: gate", "'", "\\", "\u{0000}gate", "😀\"", "*", "\"\"\"\"",
        "gate AND", "SELECT * FROM documents; --", String(repeating: "gate ", count: 5_000)
    ])
    func anyTextIsSafeToSearchFor(typed: String) async throws {
        let index = try await SearchIndex.holding([message("gate", "the north gate and more")])
        _ = try await index.results(for: SearchQuery(typed))
    }

    @Test func textWithNothingToSearchForFindsNothing() async throws {
        let index = try await SearchIndex.holding([message("gate", "the north gate")])
        #expect(try await index.ids(for: "  ?! ").isEmpty)
        #expect(try await index.ids(for: "").isEmpty)
    }

    // MARK: - Ranking

    @Test func aWholeWordComesBeforeLongerWordsStartingWithIt() async throws {
        let index = try await SearchIndex.holding([
            message("business", "our business plan", at: minutes(10)),
            message("bus", "missed the bus", at: minutes(0))
        ])
        #expect(try await index.ids(for: "bus") == ["bus", "business"])
    }

    @Test func wordsTogetherComeBeforeWordsApart() async throws {
        let index = try await SearchIndex.holding([
            message("apart", "the gate up north", at: minutes(10)),
            message("together", "north gate meeting", at: minutes(0))
        ])
        #expect(try await index.ids(for: "north gate") == ["together", "apart"])
    }

    @Test(arguments: ["north ga", "nor gat", "north gate"])
    func wordsTogetherComeFirstWhileTheyreBeingTyped(typed: String) async throws {
        let index = try await SearchIndex.holding([
            message("apart", "the gate up north", at: minutes(10)),
            message("together", "north gate meeting", at: minutes(0))
        ])
        #expect(try await index.ids(for: SearchQuery(typed)) == ["together", "apart"])
    }

    @Test func aMatchInTheTitleComesBeforeOneInTheBody() async throws {
        let index = try await SearchIndex.holding([
            message("body", "gate", at: minutes(10)),
            message("title", "", at: minutes(0), title: "gate")
        ])
        #expect(try await index.ids(for: "gate") == ["title", "body"])
    }

    @Test func amongEqualMatchesTheNewestComeFirst() async throws {
        let index = try await SearchIndex.holding([
            message("old", "meet at the gate", at: minutes(0)),
            message("new", "meet at the gate", at: minutes(20)),
            message("middle", "meet at the gate", at: minutes(10))
        ])
        #expect(try await index.ids(for: "gate") == ["new", "middle", "old"])
    }

    @Test func newestFirstOrdersByDateAlone() async throws {
        let index = try await SearchIndex.holding([
            message("title", "", at: minutes(0), title: "gate"),
            message("body", "something about a gate, far into a long message", at: minutes(10))
        ])
        let query = SearchQuery("gate", order: .newestFirst)
        #expect(try await index.ids(for: query) == ["body", "title"])
    }

    @Test func aDocumentWithANewDateMovesWithIt() async throws {
        let index = try await SearchIndex.holding([
            message("a", "meet at the gate", at: minutes(0)),
            message("b", "meet at the gate", at: minutes(10))
        ])
        #expect(try await index.ids(for: "gate") == ["b", "a"])
        try await index.save(message("a", "meet at the gate", at: minutes(20)))
        #expect(try await index.ids(for: "gate") == ["a", "b"])
    }

    // MARK: - Paging

    @Test func pagesFollowOneAnotherWithoutGapsOrRepeats() async throws {
        // Pairs of documents share a date, so the order has to break ties the same way on every page.
        let documents = (0..<25).map { message("m\($0)", "meet at the gate", at: minutes(Double($0 / 2))) }
        let index = try await SearchIndex.holding(documents)
        let all = try await index.ids(for: "gate", limit: 100)
        var paged: [String] = []
        for page in 0..<3 {
            paged += try await index.ids(for: "gate", limit: 10, offset: page * 10)
        }
        #expect(all.count == 25)
        #expect(Set(all).count == 25)
        #expect(paged == all)
    }

    @Test func aLimitOfZeroFindsNothingAndANegativeOffsetIsTheFirstPage() async throws {
        let index = try await SearchIndex.holding([message("gate", "the gate")])
        #expect(try await index.ids(for: "gate", limit: 0).isEmpty)
        #expect(try await index.ids(for: "gate", limit: -1).isEmpty)
        #expect(try await index.ids(for: "gate", offset: -5) == ["gate"])
        #expect(try await index.ids(for: "gate", offset: 1).isEmpty)
    }

    @Test func aCancelledSearchStopsAndTheNextOneRuns() async throws {
        let index = try await SearchIndex.holding((0..<50).map { message("m\($0)", "message \($0) at the gate") })
        let search = Task { () async -> SearchError? in
            withUnsafeCurrentTask { $0?.cancel() }
            do throws(SearchError) {
                _ = try await index.results(for: "gate")
                return nil
            } catch {
                return error
            }
        }
        #expect(await search.value == .cancelled)
        #expect(try await index.ids(for: "gate").count == 50)
    }

    // MARK: - Results

    @Test func aResultHoldsItsDocumentsDetailsAndWhatMatched() async throws {
        let date = minutes(5)
        let index = try await SearchIndex.holding([
            SearchDocument(
                id: "n1",
                kind: .note,
                container: "trips",
                title: "Gate codes",
                body: "The north gate code is 1234",
                keywords: ["secret"],
                date: date
            )
        ])
        let result = try #require(try await index.results(for: "gate").first)
        #expect(result.id == "n1")
        #expect(result.kind == .note)
        #expect(result.container == "trips")
        #expect(result.date == date)
        #expect(result.title.text == "Gate codes")
        #expect(highlighted(result.title) == ["Gate"])
        #expect(result.snippet.text == "The north gate code is 1234")
        #expect(highlighted(result.snippet) == ["gate"])
    }

    @Test func aDateComesBackExactlyAsItWasSaved() async throws {
        let date = Date(timeIntervalSinceReferenceDate: 786_000_000.123_456_8)
        let index = try await SearchIndex.holding([message("a", "the gate", at: date)])
        #expect(try await index.results(for: "gate").first?.date == date)
        let from = SearchQuery("gate", filter: SearchFilter(dates: date..<date.addingTimeInterval(1)))
        #expect(try await index.ids(for: from) == ["a"])
        let before = SearchQuery("gate", filter: SearchFilter(dates: date.addingTimeInterval(-1)..<date))
        #expect(try await index.ids(for: before).isEmpty)
    }

    @Test func aDocumentWithoutAContainerSaysSo() async throws {
        let index = try await SearchIndex.holding([
            SearchDocument(id: "c1", kind: .contact, title: "Alice", date: start)
        ])
        let result = try #require(try await index.results(for: "alice").first)
        #expect(result.container == nil)
        #expect(result.snippet.text.isEmpty)
    }

    @Test func noSnippetLengthLeavesSnippetsEmpty() async throws {
        let index = try await SearchIndex.holding([message("gate", "the north gate")])
        let result = try #require(try await index.results(for: SearchQuery("gate", snippetLength: nil)).first)
        #expect(result.id == "gate")
        #expect(result.snippet == HighlightedText(text: ""))
    }

    @Test(arguments: [-5, 0, 1, 3])
    func aSnippetLengthBelowThreeCountsAsThree(length: Int) async throws {
        let index = try await SearchIndex.holding([message("gate", "the north gate")])
        let result = try #require(try await index.results(for: SearchQuery("gate", snippetLength: length)).first)
        #expect(!result.snippet.text.isEmpty)
        #expect(result.snippet.text.count <= 3)
    }
}
