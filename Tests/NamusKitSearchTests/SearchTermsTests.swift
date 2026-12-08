import Testing
@testable import NamusKitSearch

/// How what a person types becomes what a search looks for.
struct SearchTermsTests {
    private typealias Term = SearchTerms.Term

    @Test func eachWordIsTheStartOfAWord() {
        #expect(SearchTerms(parsing: "North  gate").terms == [
            Term(keys: ["north"], isPrefix: true),
            Term(keys: ["gate"], isPrefix: true)
        ])
    }

    @Test func wordsJoinedByPunctuationMatchInARow() {
        #expect(SearchTerms(parsing: "e-mail").terms == [Term(keys: ["e", "mail"], isPrefix: true)])
        let email = SearchTerms(parsing: "alice@example.com")
        #expect(email.terms == [Term(keys: ["alice", "example", "com"], isPrefix: true)])
    }

    @Test(arguments: ["\"good morning\"", "“good morning”", "„good morning“", "«good morning»", "＂good morning＂"])
    func quotedWordsMatchWholeAndInARow(typed: String) {
        #expect(SearchTerms(parsing: typed).terms == [Term(keys: ["good", "morning"], isPrefix: false)])
    }

    @Test func anOpenQuotationEndsWithTheStartOfAWord() {
        #expect(SearchTerms(parsing: "see \"good morn").terms == [
            Term(keys: ["see"], isPrefix: true),
            Term(keys: ["good", "morn"], isPrefix: true)
        ])
    }

    @Test func aQuotationEndsTheWordBeforeIt() {
        #expect(SearchTerms(parsing: "see\"good morning\"now").terms == [
            Term(keys: ["see"], isPrefix: true),
            Term(keys: ["good", "morning"], isPrefix: false),
            Term(keys: ["now"], isPrefix: true)
        ])
    }

    @Test(arguments: ["", "   ", "\"\"", "?!", "-- * ( ) ^ :", "“ ”"])
    func textWithNoWordsHasNothingToLookFor(typed: String) {
        #expect(SearchTerms(parsing: typed).isEmpty)
        #expect(SearchQuery(typed).isEmpty)
    }

    @Test func aLongQueryIsSearchedByItsStart() {
        let words = (1...40).map { "word\($0)" }.joined(separator: " ")
        let terms = SearchTerms(parsing: words).terms
        #expect(terms.flatMap(\.keys).count == SearchTerms.maximumKeyCount)
        #expect(terms.first?.keys == ["word1"])
    }

    @Test func oneWordAsksForTheWholeWordOrItsStart() {
        #expect(SearchTerms(parsing: "bus").matchExpression == #"("bus" OR "bus"*)"#)
    }

    @Test func aQuotationAsksForAPhrase() {
        #expect(SearchTerms(parsing: "\"north gate\"").matchExpression == #""north gate""#)
    }

    @Test func severalWordsAskForThemAllAndForThemTogether() {
        #expect(
            SearchTerms(parsing: "north gate").matchExpression
                == #"("north"* + "gate"* OR (("north" OR "north"*) AND ("gate" OR "gate"*)))"#
        )
        #expect(
            SearchTerms(parsing: "\"good morning\" e-ma").matchExpression
                == #"("good morning" + "e ma"* OR ("good morning" AND ("e ma" OR "e ma"*)))"#
        )
    }

    @Test(arguments: [
        "AND OR NOT", "NEAR(a b, 2)", "title: gate", "-gate", "+gate", "^gate", "gate*", "(gate", "gate)",
        "\"", "a\"b\"c\"", "{title body}: x", "'", "\\", "\u{0000}", "😀\"", "*", "\"\"\"\""
    ])
    func searchSyntaxIsReadAsWords(typed: String) {
        let expression = SearchTerms(parsing: typed).matchExpression
        // Outside the phrases' strings, only the expression's own operators and brackets.
        var outside = ""
        var isInString = false
        for character in expression {
            if character == "\"" {
                isInString.toggle()
            } else if !isInString {
                outside.append(character)
            }
        }
        #expect(!isInString)
        #expect(outside.replacing("AND", with: "").replacing("OR", with: "").allSatisfy { " ()*+".contains($0) })
    }

    @Test func aQuotationMarkInAKeyIsWrittenTwice() {
        #expect(SearchTerms.phrase(["a\"b"]) == #""a""b""#)
    }

    // MARK: - Matching tokens

    @Test func aPrefixTermMatchesWordsStartingWithIt() {
        let tokens = Tokenizer.tokens(in: "किरण कल north gateway")
        let matches = SearchTerms(parsing: "क gate").matches(in: tokens)
        #expect(matches == [0..<1, 1..<2, 3..<4])
        #expect(SearchTerms(parsing: "ate").matches(in: tokens).isEmpty)
    }

    @Test func aWholeTermMatchesOnlyTheWholeWord() {
        let tokens = Tokenizer.tokens(in: "gate gateway")
        #expect(SearchTerms(parsing: "\"gate\"").matches(in: tokens) == [0..<1])
    }

    @Test func aPhraseMatchesItsWordsInARow() {
        let tokens = Tokenizer.tokens(in: "the north gate, the gate north")
        #expect(SearchTerms(parsing: "\"north gate\"").matches(in: tokens) == [1..<3])
        #expect(SearchTerms(parsing: "north-ga").matches(in: tokens) == [1..<3])
    }

    @Test func overlappingMatchesAreJoined() {
        let tokens = Tokenizer.tokens(in: "north gate")
        #expect(SearchTerms(parsing: "\"north gate\" gate").matches(in: tokens) == [0..<2])
        #expect(SearchTerms(parsing: "north gate").matches(in: tokens) == [0..<1, 1..<2])
    }

    @Test func aPrefixInAnIndianScriptMatchesWithinALetterAndItsVowelSign() {
        // "मि" is a letter and its vowel sign; "मिलते" starts with both.
        let tokens = Tokenizer.tokens(in: "कल हिन्दी में मिलते हैं")
        #expect(SearchTerms(parsing: "मि").matches(in: tokens) == [3..<4])
        #expect(SearchTerms(parsing: "हिंदी").matches(in: tokens) == [1..<2])
    }

    @Test func aHindiPrefixEndingInANasalAlsoAsksForItsAnusvara() {
        #expect(SearchTerms(parsing: "हिन").matchExpression == "(\"हिन\" OR \"हिन\"* OR \"हिं\"*)")
        #expect(SearchTerms(parsing: "हिन्").matchExpression == "(\"हिन्\" OR \"हिन्\"* OR \"हिं\"*)")
        #expect(SearchTerms(parsing: "\"हिन\"").matchExpression == "\"हिन\"")
        #expect(SearchTerms(parsing: "न").matchExpression == "(\"न\" OR \"न\"*)")
    }

    @Test func aHindiPrefixEndingInANasalIsHighlightedInTheWordItStarts() {
        let tokens = Tokenizer.tokens(in: "कल हिन्दी में")
        #expect(SearchTerms(parsing: "हिन").matches(in: tokens) == [1..<2])
        #expect(SearchTerms(parsing: "हिन्").matches(in: tokens) == [1..<2])
        #expect(SearchTerms(parsing: "कन").matches(in: tokens).isEmpty)
    }
}
