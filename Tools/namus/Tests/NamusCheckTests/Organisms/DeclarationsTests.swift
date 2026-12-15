import Testing
@testable import NamusCheck

/// The project's declarations (spec 8.3): one name, one declaration; one file per id; names the language keeps.
struct DeclarationsTests {
    private static let product = "type Product {\n  id: id plain\n}\n"

    private func codes(_ files: [String: String], vocabulary: Vocabulary = .conformance) -> [String] {
        checked(withCorpus(files), vocabulary: vocabulary).diagnostics.map(written)
    }

    @Test func aTypeNameDeclaredInTwoFilesIsN0318AtTheSecondInCodePointOrder() {
        #expect(codes(["b.nms": Self.product, "a.nms": Self.product]) == ["N0318 b.nms 1:6"])
    }

    @Test func aTypeNameOfTheVocabularyIsTaken() {
        #expect(codes(["catalog.nms": "type Text {\n  id: id plain\n}\n"]) == ["N0318 catalog.nms 1:6"])
        #expect(codes(["catalog.nms": "enum Tone {\n  case loud\n}\n"]) == ["N0318 catalog.nms 1:6"])
    }

    @Test func aScreenAndARecordShareTheTypeNames() {
        let screen = "screen Product() {\n  body {\n    Text(\"Product\")\n  }\n}\n"
        #expect(codes(["Product.nms": screen, "catalog.nms": Self.product]) == ["N0318 catalog.nms 1:6"])
    }

    @Test func twoLibraryFilesWithOneIdAreN0318AtTheFirstTokenOfTheSecond() {
        let other = "type Offer {\n  id: id plain\n}\n"
        #expect(codes(["catalog.nms": Self.product, "shop/catalog.nms": other]) == ["N0318 shop/catalog.nms 1:1"])
    }

    @Test func twoDeclarationsOfALibraryFileWithOneLowerNameAreN0318() {
        let endpoint = "endpoint feed() -> string plain {\n  backend: .api\n}\n"
        let found = codes(["feeds.nms": endpoint + endpoint])
        #expect(found.contains("N0318 feeds.nms 4:10"))
        #expect(!found.contains("N0318 feeds.nms 1:10"))
    }

    @Test(arguments: ["share.nms", "env.nms", "settings.nms", "navigate.nms", "more/theme.nms"])
    func aLibraryFileNamedForAKeptNameIsN0319AtItsFirstToken(path: String) {
        #expect(codes([path: Self.product]) == ["N0319 \(path) 1:1"])
    }

    @Test func theFirstNameOfACapabilityIsKept() {
        var vocabulary = Vocabulary.conformance
        vocabulary.capabilities = [Vocabulary.Capability("camera.capture")]
        #expect(codes(["camera.nms": Self.product], vocabulary: vocabulary) == ["N0319 camera.nms 1:1"])
        #expect(codes(["camera.nms": Self.product]) == [])
    }
}
