import Foundation
import Testing
@testable import NamusCheck

/// The bounds a source can break (spec 8.12), found at step 5: the forms and counts of the manifest's values and
/// entries, and the counts of a declaration's parameters and members, of a library file's declarations and of the
/// project's screens and endpoints.
struct BoundTests {
    /// The first error of the corpus project with `old` replaced by `new` in its manifest.
    private func manifestError(_ old: String, _ new: String) -> String? {
        firstError(withCorpus(["app.nms": corpusManifest.replacingOccurrences(of: old, with: new)]))
    }

    /// A tab entry named `name`.
    private func tab(_ name: String, systemImage: String = "house") -> String {
        "  tab \(name) {\n    root: Home()\n    systemImage: \"\(systemImage)\"\n    title: \"Home\"\n  }\n\n"
    }

    /// The corpus manifest with `root` replaced by the tab entries `tabs`.
    private func tabbed(_ tabs: [String]) -> String {
        corpusManifest.replacingOccurrences(of: "  root: Home()\n", with: "")
            .replacingOccurrences(of: "  backend api {", with: tabs.joined() + "  backend api {")
    }

    @Test func aLocaleOfAnotherFormOrGivenTwiceIsN0109() {
        #expect(manifestError("[\"en\"]", "[\"en\", \"hindi\"]") == "N0109 app.nms 3:19")
        #expect(manifestError("[\"en\"]", "[\"en\", \"en\"]") == "N0109 app.nms 3:12")
        #expect(manifestError("[\"en\"]", "[\"en\", \"hi-IN\", \"zh-Hant-TW\"]") == nil)
    }

    @Test func tabsAreTwoToSixWithASystemImageOfSmallRuns() {
        #expect(firstError(withCorpus(["app.nms": tabbed([tab("home")])])) == "N0110 app.nms 1:5")
        let seven = tabbed((1...7).map { tab("t\($0)") })
        #expect(firstError(withCorpus(["app.nms": seven])) == "N0110 app.nms " + position(of: "tab t7", in: seven))
        #expect(firstError(withCorpus(["app.nms": tabbed((1...6).map { tab("t\($0)") })])) == nil)
        let image = tabbed([tab("home", systemImage: "House"), tab("more")])
        #expect(firstError(withCorpus(["app.nms": image])) == "N0109 app.nms " + position(of: "\"House\"", in: image))
        #expect(firstError(withCorpus(["app.nms": tabbed([tab("home", systemImage: "cart.fill"), tab("more")])]))
            == nil)
    }

    @Test func aNeedsNameOfMoreThanFourPartsIsN0109() {
        let needs = "  theme: \"plain\"\n\n  needs a.b.c.d.e\n"
        #expect(manifestError("  theme: \"plain\"\n", needs) == "N0109 app.nms 9:9")
    }

    @Test func aBaseURLAndALinkURLHaveTheirForms() {
        #expect(manifestError("api.example.com", "api.exämple.com") == "N0109 app.nms 10:14")
        #expect(manifestError("https://api.example.com/v1/", "https://api.example.com/v1") == "N0109 app.nms 10:14")
        #expect(manifestError("https://api.example.com/v1/", "https://api.example.com:8443/v1/") == nil)
        let part = "  link help {\n    params: [\"topic\": .string]\n"
            + "    url: \"https://help.example.com/item-{topic}\"\n  }\n"
        #expect(manifestError("  backend api {", part + "\n  backend api {") == "N0109 app.nms 11:10")
        let whole = part.replacingOccurrences(of: "item-{topic}", with: "items/{topic}/")
        #expect(manifestError("  backend api {", whole + "\n  backend api {") == nil)
    }

    @Test func imageHostsAreAtMost16HostsNoneTwice() {
        let hosts = (1...17).map { "\"i\($0).example.com\"" }
        let many = "  imageHosts: [\(hosts.joined(separator: ", "))]\n  locales"
        #expect(manifestError("  locales", many) == "N0110 app.nms 3:15")
        #expect(manifestError("  locales", "  imageHosts: [\"a.example.com\", \"a.example.com\"]\n  locales")
            == "N0109 app.nms 3:15")
        #expect(manifestError("  locales", "  imageHosts: [\"example\"]\n  locales") == "N0109 app.nms 3:16")
    }

    @Test func aStringTableACredentialAndThemeChoicesHaveTheirBounds() {
        let lower = corpusManifest.replacingOccurrences(of: "\"Corpus\"", with: "\"corpus\"")
        var renamed = withCorpus(["app.nms": lower])
        renamed["corpus.xcstrings"] = renamed.removeValue(forKey: "Corpus.xcstrings")
        #expect(firstError(renamed) == "N0109 app.nms " + position(of: "\"corpus\"", in: lower))
        let credential = "    route: .direct\n    credential: \"main token\"\n"
        #expect(manifestError("    route: .direct\n", credential) == "N0109 app.nms 12:17")
        let theme = "  theme: \"plain\"\n"
        let nine = Array(repeating: "\"plain\"", count: 9).joined(separator: ", ")
        #expect(manifestError(theme, theme + "  themeChoices: [\(nine)]\n") == "N0110 app.nms 8:17")
        #expect(manifestError(theme, theme + "  themeChoices: [\"plain\", \"plain\"]\n") == "N0109 app.nms 8:17")
    }

    @Test func aLinksParamsAndADeepLinksPatternHaveTheirBounds() {
        let keys = ["a", "b", "c", "d", "e"]
        let params = keys.map { "\"\($0)\": .string" }.joined(separator: ", ")
        let url = "https://help.example.com/" + keys.map { "{\($0)}" }.joined(separator: "/")
        let link = "  link help {\n    params: [\(params)]\n    url: \"\(url)\"\n  }\n\n  backend api {"
        #expect(manifestError("  backend api {", link) == "N0110 app.nms 10:13")
        let deepLink = { (pattern: String) in "  deepLink \"\(pattern)\" {\n    screen: Home\n  }\n\n  backend api {" }
        #expect(manifestError("  backend api {", deepLink("Corpus://home")) == "N0109 app.nms 9:12")
        let long = "corpus://home/" + String(repeating: "a", count: 190)
        #expect(manifestError("  backend api {", deepLink(long)) == "N0110 app.nms 9:12")
        #expect(manifestError("  backend api {", deepLink("corpus://home")) == nil)
    }

    @Test func aScreenHasAtMost16AlertsAnd6ToolbarViews() {
        let alerts = (1...17).map { "  alert a\($0) {\n    title: \"A\"\n    button \"OK\"\n  }\n" }.joined()
        let many = "screen Many() {\n\(alerts)\n  body {\n    Text(\"Many\")\n  }\n}\n"
        #expect(firstError(withCorpus(["Many.nms": many])) == "N0110 Many.nms " + position(of: "alert a17", in: many))
        let item = "    ToolbarItem(placement: .primaryAction) {\n      Text(\"T\")\n    }\n"
        let bar = "screen Bar() {\n  toolbar {\n\(String(repeating: item, count: 7))  }\n\n  body {\n"
            + "    Text(\"Bar\")\n  }\n}\n"
        #expect(firstError(withCorpus(["Bar.nms": bar])) == "N0110 Bar.nms " + position(of: "ToolbarItem", 7, in: bar))
        let six = bar.replacingOccurrences(of: String(repeating: item, count: 7),
                                           with: String(repeating: item, count: 6))
        #expect(firstError(withCorpus(["Bar.nms": six])) == nil)
    }

    /// A name in `needs` that the vocabulary doesn't register is an error of its own (0.1 §8), so the count of
    /// 129 names is looked for among the diagnostics.
    @Test func theManifestHasAtMost16BackendsAnd128Needs() {
        let backends = (1...17).map { index in
            "  backend b\(index) {\n    baseURL: \"https://b\(index).example.com/\"\n    route: .direct\n  }\n"
        }
        let manifest = corpusManifest.replacingOccurrences(of: "  backend api {",
                                                           with: backends.joined() + "\n  backend api {")
        let seventeenth = "N0110 app.nms " + position(of: "backend b17", in: manifest)
        #expect(firstError(withCorpus(["app.nms": manifest])) == seventeenth)
        let names = (1...129).map { "a.n\($0)" }.joined(separator: ", ")
        let theme = "  theme: \"plain\"\n"
        let needs = corpusManifest.replacingOccurrences(of: theme, with: theme + "\n  needs \(names)\n")
        let diagnostics = checked(withCorpus(["app.nms": needs])).diagnostics.map(written)
        #expect(diagnostics.contains("N0110 app.nms " + position(of: "a.n129", in: needs)))
    }

    @Test func aScreenHasAtMost16ParametersAnd64States() {
        let parameters = (1...17).map { "p\($0): integer plain" }.joined(separator: ", ")
        let wide = "screen Wide(\(parameters)) {\n  body {\n    Text(\"Wide\")\n  }\n}\n"
        #expect(firstError(withCorpus(["Wide.nms": wide])) == "N0110 Wide.nms " + position(of: "p17", in: wide))
        let states = (1...65).map { "  state s\($0): integer plain = 0\n" }.joined()
        let full = "screen Full() {\n\(states)\n  body {\n    Text(\"Full\")\n  }\n}\n"
        #expect(firstError(withCorpus(["Full.nms": full])) == "N0110 Full.nms 66:3")
    }

    @Test func aLibraryFileHasAtMost64TypesAndEnumerations() {
        let kinds = (1...65).map { "enum E\($0) {\n  case a\n}\n" }.joined(separator: "\n")
        let expected = "N0110 kinds.nms " + position(of: "enum E65", in: kinds)
        #expect(firstError(withCorpus(["kinds.nms": kinds])) == expected)
    }

    @Test func theProjectHasAtMost300ScreensAnd256EndpointsWithABackend() {
        var screens = withCorpus([:])
        for index in 1...300 {
            let name = String(format: "S%03d", index)
            screens[name + ".nms"] = "screen \(name)() {\n  body {\n    Text(\"\(name)\")\n  }\n}\n"
        }
        #expect(firstError(screens) == "N0110 S300.nms 1:1")
        var endpoints = withCorpus([:])
        for file in 1...5 {
            endpoints["e\(file).nms"] = (1...52).map { index in
                "endpoint p\((file - 1) * 52 + index)() -> integer plain {\n  backend: .api\n  method: .post\n"
                    + "  path: \"p\"\n}\n"
            }.joined(separator: "\n")
        }
        #expect(firstError(endpoints) == "N0110 e5.nms " + position(of: "endpoint p257", in: endpoints["e5.nms"] ?? ""))
    }
}
