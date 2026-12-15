import Testing
@testable import NamusCheck

/// Type expressions (spec 8.5.2): what a written type names, and what is wrong when it names none.
struct TypeExpressionTests {
    private func screen(_ parameter: String) -> [String: String] {
        withCorpus(["Extra.nms": "screen Extra(value: \(parameter) plain) {\n  body {\n    Text(\"Extra\")\n  }\n}\n"])
    }

    @Test(arguments: [
        "integer", "list<string>", "string?", "list<id>?", "money", "Tone", "Product", "list<Product>", "Kind?"
    ])
    func aTypeOfTheLanguageTheProjectOrTheVocabularyIsAccepted(type: String) {
        var files = screen(type)
        files["catalog.nms"] = "type Product {\n  id: id plain\n}\n\nenum Kind {\n  case shirt\n}\n"
        #expect(firstError(files) == nil)
    }

    @Test func aNameThatNamesNoTypeIsN0312WithTheTypesAsCandidates() throws {
        let found = try #require(checked(screen("Prodct")).firstError)
        #expect(written(found) == "N0312 Extra.nms 1:21")
        #expect(found.candidates.first == "Tone")
    }

    @Test func aNameDeclaredAsSomethingElseHasNoCandidates() throws {
        let found = try #require(checked(screen("Home")).firstError)
        #expect(written(found) == "N0312 Extra.nms 1:21")
        #expect(found.candidates.isEmpty)
        #expect(found.message.contains("screen"))
    }

    @Test(arguments: ["list", "integer<string>", "list<string, id>", "Tone<id>"])
    func theWrongNumberOfTypeArgumentsIsN0119AtTheName(type: String) {
        let expected = type.hasPrefix("Tone") ? "N1901 Extra.nms 1:21" : "N0119 Extra.nms 1:21"
        #expect(firstError(screen(type)) == expected)
    }

    @Test(arguments: ["map<string, integer>", "result<string, ErrorKind>", "ui.Button"])
    func typesOfALaterRevisionAreN1901AtTheirFirstToken(type: String) {
        #expect(firstError(screen(type)) == "N1901 Extra.nms 1:21")
    }

    @Test func aRecordFieldsTypeIsResolved() {
        #expect(firstError(withCorpus(["catalog.nms": "type Product {\n  kind: Knd plain\n}\n"]))
            == "N0312 catalog.nms 2:9")
    }

    @Test func aTypeInAFileWithASyntaxErrorIsNotReported() {
        let files = withCorpus(["catalog.nms": "type Product {\n  kind: Knd plain\n  )\n}\n"])
        #expect(!checked(files).diagnostics.contains { $0.code.description == "N0312" })
    }
}
