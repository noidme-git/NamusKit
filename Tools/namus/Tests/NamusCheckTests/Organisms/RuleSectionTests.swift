import Foundation
import Testing
@testable import NamusCheck

/// A diagnostic names, as its `rule`, the section that defines its rule (spec 7.1): a value of the wrong form is
/// N0401 under the section whose table or place takes the value, wherever the check finds it.
struct RuleSectionTests {
    /// A project whose first error is N0401 at `needle`, the `occurrence`th in `file`, by the rule of `rule`.
    struct Example: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let files: [String: String]
        let file: String
        let needle: String
        let occurrence: Int
        let rule: String

        init(_ description: String, _ files: [String: String], at needle: String, _ occurrence: Int = 1,
             in file: String, rule: String) {
            testDescription = description
            self.files = files
            self.file = file
            self.needle = needle
            self.occurrence = occurrence
            self.rule = rule
        }
    }

    /// The corpus manifest with `old` put as `new`.
    private static func manifest(_ old: String, _ new: String) -> [String: String] {
        ["app.nms": corpusManifest.replacingOccurrences(of: old, with: new)]
    }

    /// A screen named `name` with the parameters `parameters`, whose body is `if condition { Text("Yes") }`.
    private static func condition(_ name: String, _ parameters: String, _ condition: String) -> [String: String] {
        ["\(name).nms": "screen \(name)(\(parameters)) {\n  body {\n    if \(condition) {\n      Text(\"Yes\")\n"
            + "    }\n  }\n}\n"]
    }

    /// A screen that asks for `permission` in an action, with the manifest that needs `permission.request`.
    private static let asking = manifest("  theme: \"plain\"\n", "  theme: \"plain\"\n\n  needs permission.request\n")
        .merging(["Ask.nms": "screen Ask() {\n  state asked: bool plain = false\n\n  action ask() {\n    do {\n"
            + "      let granted = try await permission.request(\"cam\" + \"era\")\n      asked = granted\n"
            + "    } catch {\n      asked = false\n    }\n  }\n\n  body {\n    Button(\"Ask\") {\n"
            + "      on tap { ask() }\n    }\n  }\n}\n"]) { $1 }

    static let examples: [Example] = [
        Example("a root with arguments", manifest("root: Home()", "root: Home(code: \"a\")"),
                at: "Home(code", in: "app.nms", rule: "8.8.1"),
        Example("theme choices given by a string",
                manifest("  theme: \"plain\"\n", "  theme: \"plain\"\n  themeChoices: \"plain\"\n"),
                at: "\"plain\"", 2, in: "app.nms", rule: "8.8.1"),
        Example("a link's params given by a string",
                manifest("  backend api {", "  link help {\n    url: \"https://example.com/help\"\n"
                         + "    params: \"topic\"\n  }\n\n  backend api {"),
                at: "\"topic\"", in: "app.nms", rule: "8.8.1"),
        Example("a backend's write budget given by a number",
                manifest("    route: .direct\n", "    route: .direct\n    writeBudget: 5\n"),
                at: "5\n", in: "app.nms", rule: "8.8.1"),
        Example("a screen's search given by a number",
                ["Find.nms": "screen Find() {\n  search: 5\n\n  body {\n    Text(\"Find\")\n  }\n}\n"],
                at: "5\n", in: "Find.nms", rule: "8.8.2"),
        Example("an endpoint's query given by a string",
                ["feeds.nms": "endpoint posts() -> list<string> plain {\n  backend: .api\n  method: .get\n"
                    + "  path: \"posts\"\n  query: \"page\"\n}\n"],
                at: "\"page\"", in: "feeds.nms", rule: "8.8.5"),
        Example("a theme chosen by an expression",
                ["Shelf.nms": "screen Shelf() {\n  body {\n    Button(\"Theme\") {\n"
                    + "      on tap { theme.choose(\"pl\" + \"ain\") }\n    }\n  }\n}\n"],
                at: "\"pl\"", in: "Shelf.nms", rule: "8.11.2"),
        Example("a permission given by an expression", asking, at: "\"cam\"", in: "Ask.nms", rule: "8.11.2"),
        Example("a match over a string",
                ["Pick.nms": "screen Pick(name: string plain) {\n  body {\n    match name {\n"
                    + "      case _ => Text(\"Any\")\n    }\n  }\n}\n"],
                at: "name {", in: "Pick.nms", rule: "8.10.5"),
        Example("a prefix minus on a string", condition("Sign", "name: string plain", "-name == \"\""),
                at: "name ==", in: "Sign.nms", rule: "8.5.5"),
        Example("an index of a string", condition("Letter", "name: string plain", "name[0] == \"a\""),
                at: "name[", in: "Letter.nms", rule: "8.5.5"),
        Example("an order of two bools", condition("Order", "flag: bool plain", "flag < flag"),
                at: "flag <", in: "Order.nms", rule: "8.5.5"),
        Example("a count of a string", condition("Size", "name: string plain", "count(name) > 0"),
                at: "name)", in: "Size.nms", rule: "8.5.6"),
        Example("a least of a string", condition("Least", "name: string plain", "min(name, \"a\") == \"a\""),
                at: "name,", in: "Least.nms", rule: "8.5.6")
    ]

    @Test(arguments: examples)
    func aValueOfTheWrongFormNamesTheSectionThatTakesIt(_ example: Example) throws {
        let found = try #require(checked(withCorpus(example.files)).firstError)
        let text = try #require(withCorpus(example.files)[example.file])
        #expect(written(found) == "N0401 \(example.file) " + position(of: example.needle, example.occurrence, in: text))
        #expect(found.rule == example.rule)
    }
}
