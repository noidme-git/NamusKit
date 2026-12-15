import Testing
@testable import NamusCheck

/// The structure checks of 5.2 and 5.4, which a compiler applies after parsing, and the text rule of 4.11.6.
struct StructureCheckTests {
    private static let screen = "screen Extra() {\n  body {\n    Text(\"Extra\")\n  }\n}\n"

    // MARK: - N1045: a file's declarations fit its kind

    @Test func aSecondDeclarationInADeclarationFileIsN1045AtIt() {
        let text = Self.screen + "type Product {\n  id: id plain\n}\n"
        #expect(firstError(withCorpus(["Extra.nms": text])) == "N1045 Extra.nms 6:1")
    }

    @Test func aScreenInALibraryFileIsN1045AtIt() {
        let text = "type Product {\n  id: id plain\n}\n" + Self.screen
        #expect(firstError(withCorpus(["shop.nms": text])) == "N1045 shop.nms 4:1")
    }

    @Test func aManifestHoldsOnlyTheApp() {
        let manifest = corpusManifest + "type Product {\n  id: id plain\n}\n"
        #expect(firstError(withCorpus(["app.nms": manifest])) == "N1045 app.nms 14:1")
    }

    // MARK: - N1046: a file's name fits its declaration

    @Test(arguments: [
        ("Main.nms", screen),
        ("extra.nms", screen),
        ("Shop.nms", "type Product {\n  id: id plain\n}\n"),
        ("shop_items.nms", "type Product {\n  id: id plain\n}\n")
    ])
    func aNameThatDoesNotFitIsN1046AtTheFirstToken(path: String, text: String) {
        #expect(firstError(withCorpus([path: text])) == "N1046 \(path) 1:1")
    }

    @Test func twoNamesThatDifferOnlyInCaseAreN1046AtTheSecondInCodePointOrder() {
        let files = withCorpus(["more/Extra.nms": Self.screen, "more/extra.nms": "type Product {\n  id: id plain\n}\n"])
        let found = checked(files).diagnostics.filter { $0.code.description == "N1046" }.map(written)
        #expect(found == ["N1046 more/extra.nms 1:1"])
    }

    @Test func theSameNameInTwoFoldersIsNotN1046() {
        let files = withCorpus(["a/Extra.nms": Self.screen, "b/extra.nms": "type Product {\n  id: id plain\n}\n"])
        #expect(!checked(files).diagnostics.contains { $0.code.description == "N1046" })
    }

    /// Two folders whose names differ only in case are two folders: 5.2's rule is about the files of one. Two
    /// library files with one base name in them would write one file of the bundle, which 8.3's rule refuses.
    @Test func filesInFoldersWhoseNamesDifferOnlyInCaseAreHeldTo8Point3NotN1046() {
        let files = withCorpus([
            "Shop/extra.nms": "type Product {\n  id: id plain\n}\n",
            "shop/extra.nms": "type Order {\n  id: id plain\n}\n"
        ])
        #expect(!checked(files).diagnostics.contains { $0.code.description == "N1046" })
        #expect(firstError(files) == "N0318 shop/extra.nms 1:1")
    }

    // MARK: - N1048: the members a declaration takes

    @Test(arguments: [
        ("  persist state count: integer plain = 0\n", "2:3"),
        ("  needs api.send\n", "2:3"),
        ("  bottom {\n    Text(\"A\")\n  }\n  bottom {\n    Text(\"B\")\n  }\n", "5:3"),
        ("  event done()\n", "2:3")
    ])
    func aMemberTheDeclarationDoesNotTakeIsN1048AtItsFirstToken(member: String, place: String) {
        let text = "screen Keep() {\n" + member + "  body {\n    Text(\"Keep\")\n  }\n}\n"
        #expect(firstError(withCorpus(["Keep.nms": text])) == "N1048 Keep.nms \(place)")
    }

    @Test func aPropertyInAComponentIsN1048() {
        let text = "molecule Card() {\n  title: \"Card\"\n  Text(\"Card\")\n}\n"
        #expect(firstError(withCorpus(["Card.nms": text])) == "N1048 Card.nms 2:3")
    }

    // MARK: - N1006: the text rule

    @Test(arguments: [
        ("()", "Text(\"abc\\u{202e}def\")"),
        ("(name: string plain)", "Text(\"{name}\\u{fe0f}\")"),
        ("()", "Text(\"\\u{0007}\")")
    ])
    func aLiteralThatBreaksTheTextRuleIsN1006AtTheLiteral(parameters: String, call: String) {
        let text = "screen Extra\(parameters) {\n  body {\n    \(call)\n  }\n}\n"
        #expect(firstError(withCorpus(["Extra.nms": text])) == "N1006 Extra.nms 3:10")
    }

    @Test func aLongLiteralCountsEachInterpolationAsOneCharacter() {
        let fits = String(repeating: "a", count: 4_095)
        let text = "screen Extra(name: string plain) {\n  body {\n    Text(\"\(fits){name}\")\n  }\n}\n"
        #expect(firstError(withCorpus(["Extra.nms": text])) == nil)
        let long = text.replacing("{name}", with: "{name}b")
        #expect(firstError(withCorpus(["Extra.nms": long])) == "N1006 Extra.nms 3:10")
    }
}
