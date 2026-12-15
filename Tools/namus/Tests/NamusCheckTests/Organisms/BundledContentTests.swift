import Testing
@testable import NamusCheck

/// Bundled content (spec 8.8.5): a source that reads a `bundled` endpoint needs the project's file `data/n.json`,
/// found at step 5; an endpoint that no source reads isn't lowered, so its file isn't looked for.
struct BundledContentTests {
    /// The library `promos.nms`, with one bundled endpoint `offers`.
    private static let promos = "endpoint offers() -> list<string> plain {\n  bundled: \"offers\"\n}\n"

    /// The screen `Offers`, reading `promos.offers()` as a source when `reads`.
    private static func offers(reads: Bool) -> String {
        let source = reads ? "  source deals: loadable<list<string>> = promos.offers()\n\n" : ""
        return "screen Offers() {\n" + source + "  body {\n    Text(\"Offers\")\n  }\n}\n"
    }

    @Test func aSourceOfBundledContentNeedsItsFileAStep5Rule() {
        let files = withCorpus(["promos.nms": Self.promos, "Offers.nms": Self.offers(reads: true)])
        let checked = checked(files)
        #expect(checked.firstError.map(written) == "N0303 promos.nms " + position(of: "\"offers\"", in: Self.promos))
        #expect(checked.ofStep5.contains { $0.code == .unknownSource })
        #expect(firstError(files.merging(["data/offers.json": "[\"Half off\"]"]) { $1 }) == nil)
        #expect(firstError(withCorpus(["promos.nms": Self.promos, "Offers.nms": Self.offers(reads: false)])) == nil)
    }
}
