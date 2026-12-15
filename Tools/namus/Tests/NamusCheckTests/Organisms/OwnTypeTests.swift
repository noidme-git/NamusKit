import Testing
@testable import NamusCheck

/// Own types (spec 5.2, 8.3, 8.4.1): the `type` and `enum` declarations after a declaration file's screen or
/// component, TypeNames of the project that only their own file sees.
struct OwnTypeTests {
    private static let problem = "enum Problem {\n  case none\n  case wrongDetails\n}\n"
    private static let signIn = "screen SignIn() {\n  state problem: Problem plain = .none\n\n  Text(\"Sign in\")\n}\n"

    @Test func aScreensOwnTypesFollowItInItsFile() {
        #expect(firstError(withCorpus(["SignIn.nms": Self.signIn + "\n" + Self.problem])) == nil)
    }

    /// A file that holds a screen is a declaration file wherever the screen stands, so an own type before it, or an
    /// endpoint after it, is N1045 at that declaration (5.2).
    @Test func anOwnTypeBeforeItsScreenOrAnEndpointBesideItIsN1045() {
        #expect(firstError(withCorpus(["SignIn.nms": Self.problem + "\n" + Self.signIn])) == "N1045 SignIn.nms 1:1")
        let endpoint = "endpoint problems() -> list<string> plain {\n  backend: .api\n  method: .get\n"
            + "  path: \"problems\"\n}\n"
        let file = Self.signIn + "\n" + Self.problem + "\n" + endpoint
        #expect(firstError(withCorpus(["SignIn.nms": file])) == "N1045 SignIn.nms 12:1")
    }

    @Test func anotherFileThatNamesAnOwnTypeIsN0312WithoutItAmongTheCandidates() throws {
        let help = "screen Help(problem: Problem plain) {\n  Text(\"Help\")\n}\n"
        let files = withCorpus(["SignIn.nms": Self.signIn + "\n" + Self.problem, "Help.nms": help])
        let first = try #require(checked(files).firstError)
        #expect(written(first) == "N0312 Help.nms 1:22")
        #expect(!first.candidates.isEmpty && !first.candidates.contains("Problem"))
        #expect(first.message.contains("SignIn.nms"))
    }

    @Test func anOwnTypeIsATypeNameOfTheProject() {
        let ribbon = "component Ribbon() {\n  Text(\"New\")\n}\n\nenum Problem {\n  case none\n}\n"
        let files = withCorpus(["SignIn.nms": Self.signIn + "\n" + Self.problem, "Ribbon.nms": ribbon])
        #expect(firstError(files) == "N0318 SignIn.nms 7:6")
    }

    /// Own types write a data file with the id of their screen (9.5.4), so `screen FAQ`'s clash with `faq.nms`.
    @Test func ownTypesWriteADataFileWithTheIDOfTheirScreen() {
        let faq = "screen FAQ() {\n  state topic: Topic plain = .billing\n\n  Text(\"Help\")\n}\n\n"
            + "enum Topic {\n  case billing\n  case delivery\n}\n"
        let files = withCorpus(["faq.nms": "type Answer {\n  text: string plain\n}\n", "help/FAQ.nms": faq])
        #expect(firstError(files) == "N0318 help/FAQ.nms 7:6")
    }
}
