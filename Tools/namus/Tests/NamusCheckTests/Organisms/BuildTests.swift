import NamusSyntax
import Testing
@testable import NamusCheck

/// What a project is checked for (spec 7.3): a text not yet translated (N0702) and a name not yet read (N1110) are
/// errors in a release build and warnings in a debug build. Every other code has the one severity its rule gives.
struct BuildTests {
    /// The corpus project with the screen `Tags`, whose `for` names a position it never reads.
    private let unreadPosition = withCorpus(["Tags.nms": "screen Tags(tags: list<string> plain) {\n  List {\n"
        + "    for tag, i in tags key tag {\n      Text(tag)\n    }\n  }\n}\n"])

    /// The corpus project in English and Hindi, with the screen `Hello`, whose words have no Hindi translation.
    private let untranslated = withCorpus([
        "app.nms": corpusManifest.replacingOccurrences(of: "[\"en\"]", with: "[\"en\", \"hi\"]"),
        "Hello.nms": "screen Hello() {\n  Text(\"Hello\")\n}\n"
    ])

    /// Each diagnostic of `project` checked for `build`, its code and its severity.
    private func severities(_ project: [String: String], for build: Build) -> [String] {
        checked(project, for: build).diagnostics.map { "\($0.code) \($0.severity.rawValue)" }
    }

    @Test func aNameNotYetReadIsAWarningInADebugBuildAndAnErrorInARelease() {
        #expect(severities(unreadPosition, for: .debug) == ["N1110 warning"])
        #expect(checked(unreadPosition, for: .debug).firstError == nil)
        #expect(severities(unreadPosition, for: .release) == ["N1110 error"])
    }

    @Test func aTextNotYetTranslatedIsAWarningInADebugBuildAndAnErrorInARelease() {
        #expect(severities(untranslated, for: .debug) == ["N0702 warning"])
        #expect(severities(untranslated, for: .release) == ["N0702 error"])
    }

    /// A warning of step 3 in a debug build leaves the rules of the IR to count (8.1): only an error stops them.
    @Test func aWarningOfADebugBuildLeavesTheRulesOfTheIRToCount() {
        var project = unreadPosition
        project["Brand.nms"] = "screen Brand() {\n  Text(verbatim(\"\\u{200f}Acme\"))\n}\n"
        #expect(severities(project, for: .debug) == ["N0105 error", "N1110 warning"])
        #expect(severities(project, for: .release) == ["N1110 error"])
    }

    @Test func everyOtherCodeHasOneSeverityInEitherBuild() {
        let unknown = withCorpus(["Count.nms": "screen Count() {\n  Text(cuont)\n}\n"])
        #expect(severities(unknown, for: .debug) == severities(unknown, for: .release))
        #expect(checked(unknown, for: .debug).firstError?.code == .unknownName)
    }
}
