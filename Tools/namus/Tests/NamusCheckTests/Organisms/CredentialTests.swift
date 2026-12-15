import Foundation
import Testing
@testable import NamusCheck

/// No credential in a string (spec 8.7.4): every string literal but a map literal's keys is read piece by piece with
/// LooksLikeCredential, and one that looks like a credential is N0116 at the literal, an error of step 3.
struct CredentialTests {
    /// Thirty-two characters, each once: capital and small letters and digits, 5 bits a character.
    private static let random = "aB3dE5fG7hJ9kL1mnP2qR4sT6uV8wX0y"
    /// The same characters, cut in two by a `/`.
    private static let halves = "aB3dE5fG7hJ9kL1m/nP2qR4sT6uV8wX0y"

    /// The first error of the corpus project with a screen `Show` whose body is `Text(text)` and whose parameters
    /// are `parameters`.
    private func textError(_ text: String, parameters: String = "") -> String? {
        firstError(withCorpus(["Show.nms": "screen Show(\(parameters)) {\n  body {\n    Text(\(text))\n  }\n}\n"]))
    }

    /// The first error of the corpus project with `old` replaced by `new` in its manifest.
    private func manifestError(_ old: String, _ new: String) -> String? {
        firstError(withCorpus(["app.nms": corpusManifest.replacingOccurrences(of: old, with: new)]))
    }

    @Test func aBearerTokenInTextIsN0116AtTheLiteral() {
        #expect(textError("\"Bearer abcdefghijklmnop\"") == "N0116 Show.nms 3:10")
        #expect(textError("\"the BEARER of this card\"") == "N0116 Show.nms 3:10")
        #expect(textError("\"Bearer\"") == nil)
    }

    @Test func aPEMBlockAJSONWebTokenAndAWellKnownPrefixAreN0116() {
        #expect(textError("\"-----BEGIN CERTIFICATE\"") == "N0116 Show.nms 3:10")
        #expect(textError("\"eyJaaaaaaaaaa.bbbbbbbbbbbb.cccccccccccc\"") == "N0116 Show.nms 3:10")
        #expect(textError("\"eyJaaaaaaaaaa..bbbbbbbbbbbbbbbbbbbb\"") == nil)
        let key = "screen Keys() {\n  state key: string plain = \"sk_live_abcdefgh12\"\n\n  body {\n"
            + "    Text(key)\n  }\n}\n"
        #expect(firstError(withCorpus(["Keys.nms": key])) == "N0116 Keys.nms 2:29")
        #expect(textError("\"sk_live_abcdefg\"") == nil)
    }

    @Test func aLongRunOfHighEntropyIsN0116AndEntropyIsComparedExactly() {
        #expect(textError("\"\(Self.random)\"") == "N0116 Show.nms 3:10")
        #expect(textError("\"\(Self.random.dropLast())\"") == nil)
        let sixteenTwice = String(Self.random.prefix(16)) + String(Self.random.prefix(16))
        #expect(textError("\"\(sixteenTwice)\"") == "N0116 Show.nms 3:10")
        let fifteenTwiceAndTwo = String(Self.random.prefix(15)) + String(Self.random.prefix(15)) + "aa"
        #expect(textError("\"\(fifteenTwiceAndTwo)\"") == nil)
        #expect(textError("\"\(Self.random.lowercased())\"") == nil)
    }

    @Test func anInterpolationCutsTheLiteralIntoRuns() {
        let cut = "\"\(Self.random.prefix(16)){name}\(Self.random.dropFirst(16))\""
        #expect(textError(cut, parameters: "name: string plain") == nil)
        #expect(textError("\"\(Self.halves)\"") == "N0116 Show.nms 3:10")
    }

    @Test func aURLPlaceIsCutAtEachSlash() {
        let link = "  link docs {\n    url: \"https://example.com/\(Self.halves)\"\n  }\n"
        #expect(manifestError("  backend api {", link + "\n  backend api {") == nil)
    }

    @Test func aBackendCredentialIsReadAndAMapKeyIsNot() {
        let credential = "    credential: \"\(Self.random)\"\n"
        #expect(manifestError("    route: .direct\n", "    route: .direct\n" + credential) == "N0116 app.nms 12:17")
        let feeds = "endpoint posts() -> list<string> plain {\n  backend: .api\n  method: .get\n  path: \"posts\"\n"
        let keyed = feeds + "  query: [\"\(Self.random)\": \"on\"]\n}\n"
        #expect(firstError(withCorpus(["feeds.nms": keyed])) == nil)
        let valued = feeds + "  query: [\"mode\": \"\(Self.random)\"]\n}\n"
        #expect(firstError(withCorpus(["feeds.nms": valued])) == "N0116 feeds.nms 5:19")
    }
}
