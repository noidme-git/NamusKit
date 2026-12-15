import NamusSyntax
import Testing
@testable import NamusCheck

/// Keys and the catalog (spec 8.7.3): a string literal on its own in a text place lowers to words, whose key the
/// compiler derives from its format string, and every other locale translates it with the same placeholders. An
/// interpolation there reads a value a person can read (8.7.2).
struct WordsTests {
    /// An interpolation of `path`, for words built by hand.
    private static func value(_ path: String) -> StringLiteralValue.Part {
        .interpolation(path: path, range: 0..<0)
    }

    @Test func aKeyIsTheDeclarationsNameAndTheHashOfTheFormatString() {
        let quantity = Words([.text("Quantity: "), Self.value("quantity")], kinds: [.integer], declaration: "Product")
        #expect(quantity.format == "Quantity: %1$lld")
        #expect(quantity.key == "product.te5b5382e500d")
        let left = Words([Self.value("done"), .text(" of "), Self.value("total"), .text(" left")],
                         kinds: [.integer, .integer], declaration: "Left")
        #expect(left.format == "%1$lld of %2$lld left")
        #expect(left.key == "left.t0d414cba894f")
        #expect(Words([.text("50% off")], kinds: [], declaration: "Sale").format == "50%% off")
        #expect(Words([.text("Hi "), Self.value("name")], kinds: [.object], declaration: "Sale").format == "Hi %1$@")
    }

    @Test func aTranslationsPlaceholdersAreReadFromItsStart() {
        #expect(Placeholder.read("%3$lld and %1$@")
            == [Placeholder(position: 3, kind: .integer), Placeholder(position: 1, kind: .object)])
        #expect(Placeholder.read("%lld of %@")
            == [Placeholder(position: 1, kind: .integer), Placeholder(position: 2, kind: .object)])
        #expect(Placeholder.read("100%% sure") == [])
        for refused in ["%d", "%s", "%1$d", "%5lld", "50% off", "%", "%0$@", "%01$@", "%1$lld and %@"] {
            #expect(Placeholder.read(refused) == nil, "\(refused)")
        }
    }

    /// The screen `Left`, which shows `"{count} left"`.
    private static let left = "screen Left() {\n  state count: integer plain = 3\n\n  body {\n"
        + "    Text(\"{count} left\")\n  }\n}\n"

    /// The corpus project in English and Hindi, with the screen `Left` and a catalog that gives the key of
    /// `"{count} left"` the string unit `hindi` in Hindi, if any, and the plural variations `english` in English.
    private func project(hindi: String?, english: [String: String] = [:]) -> [String: String] {
        let key = Words([Self.value("count"), .text(" left")], kinds: [.integer], declaration: "Left").key
        func unit(_ value: String) -> String {
            "{\"stringUnit\": {\"state\": \"translated\", \"value\": \"\(value)\"}}"
        }
        var localizations: [String] = []
        if let hindi { localizations.append("\"hi\": \(unit(hindi))") }
        if !english.isEmpty {
            let forms = english.keys.sorted().map { "\"\($0)\": \(unit(english[$0] ?? ""))" }.joined(separator: ", ")
            localizations.append("\"en\": {\"variations\": {\"plural\": {\(forms)}}}")
        }
        let catalog = "{\"sourceLanguage\": \"en\", \"strings\": {\"\(key)\": {\"localizations\": {"
            + localizations.joined(separator: ", ") + "}}}, \"version\": \"1.0\"}"
        let manifest = corpusManifest.replacingOccurrences(of: "[\"en\"]", with: "[\"en\", \"hi\"]")
        return withCorpus(["app.nms": manifest, "Left.nms": Self.left, "Corpus.xcstrings": catalog])
    }

    @Test func everyOtherLocaleTranslatesTheWordsWithTheirPlaceholders() {
        #expect(firstError(project(hindi: nil)) == "N0702 Left.nms 5:10")
        #expect(firstError(project(hindi: "%1$lld बचे")) == nil)
        #expect(firstError(project(hindi: "%lld बचे")) == nil)
        #expect(firstError(project(hindi: "बचे हुए")) == "N0703 Left.nms 5:10")
        #expect(firstError(project(hindi: "%1$@ बचे हैं")) == "N1207 Left.nms 5:10")
        #expect(firstError(project(hindi: "%2$lld बचे")) == "N1207 Left.nms 5:10")
        #expect(firstError(project(hindi: "%1$lld बचे हैं, 50% छूट")) == "N1207 Left.nms 5:10")
    }

    @Test func aPluralVariationOfTheSourceLocaleHasThePlaceholdersToo() {
        let kept = ["one": "%1$lld item left", "other": "%1$lld items left"]
        #expect(firstError(project(hindi: "%1$lld बचे", english: kept)) == nil)
        let leftOut = ["one": "one item left", "other": "%1$lld items left"]
        #expect(firstError(project(hindi: "%1$lld बचे", english: leftOut)) == "N0703 Left.nms 5:10")
    }

    @Test func anInterpolationInATextPlaceReadsAValueAPersonCanRead() {
        func screen(_ state: String, _ body: String) -> String {
            "screen Show() {\n  state \(state)\n\n  body {\n\(body)  }\n}\n"
        }
        let list = screen("items: list<string> plain = []", "    Text(\"{items}\")\n")
        #expect(firstError(withCorpus(["Show.nms": list])) == "N0401 Show.nms " + position(of: "items}", in: list))
        let optional = screen("nick: string? plain = null", "    Text(\"{nick}\")\n")
        #expect(firstError(withCorpus(["Show.nms": optional]))
            == "N0406 Show.nms " + position(of: "nick}", in: optional))
        let proven = screen("nick: string? plain = null", "    if nick != null {\n      Text(\"{nick}\")\n    }\n")
        #expect(firstError(withCorpus(["Show.nms": proven])) == nil)
    }

    @Test func twoLiteralsThatDeriveOneKeyFromTwoFormatStringsAreN1106AtTheSecond() {
        var model = CheckedModel()
        let first = Words(format: "%1$lld left", key: "left.t000000000000", kinds: [.integer])
        let second = Words(format: "%1$@ left", key: "left.t000000000000", kinds: [.object])
        let kept = model.addWords(first, at: CheckedModel.NodeID(file: "Left.nms", index: 4))
        let again = model.addWords(first, at: CheckedModel.NodeID(file: "Left.nms", index: 9))
        let other = model.addWords(second, at: CheckedModel.NodeID(file: "Left.nms", index: 12))
        #expect(kept && again && !other)
        #expect(model.words.count == 3)
    }
}
