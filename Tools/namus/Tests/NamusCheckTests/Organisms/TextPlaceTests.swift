import Testing
@testable import NamusCheck

/// Text places (spec 8.7.1, 8.7.2): an expression that gives a constant string stands there only as a string literal
/// on its own, and an interpolation stands only in a string literal in a text place.
struct TextPlaceTests {
    /// The screen `Switch`: a state `isOn` and a state `name`, then `members`, then a body of `body`.
    private func screen(_ body: String, members: String = "") -> String {
        "screen Switch() {\n  state isOn: bool plain = false\n  state name: string plain = \"\"\n\n" + members
            + "  body {\n" + body + "  }\n}\n"
    }

    /// The first error of the corpus project with the screen `Switch` of `body` and `members`.
    private func error(_ body: String, members: String = "") -> String? {
        firstError(withCorpus(["Switch.nms": screen(body, members: members)]))
    }

    /// Where `needle` starts in the screen `Switch` of `body` and `members`.
    private func at(_ needle: String, in body: String, members: String = "") -> String {
        "Switch.nms " + position(of: needle, in: screen(body, members: members))
    }

    @Test func aConstantStringOtherThanALiteralOnItsOwnInATextPlaceIsN0404() {
        let chosen = "    Text(isOn ? \"On\" : \"Off\")\n"
        #expect(error(chosen) == "N0404 " + at("isOn ?", in: chosen))
        let optional = "    Text(isOn ? \"On\" : null)\n"
        #expect(error(optional) == "N0404 " + at("isOn ?", in: optional))
        let coalesced = "    Text((isOn ? \"On\" : null) ?? \"Off\")\n"
        #expect(error(coalesced) == "N0404 " + at("(isOn", in: coalesced))
        let notOptional = "    Text(\"a\" ?? \"b\")\n"
        #expect(error(notOptional) == "N0401 " + at("\"a\"", in: notOptional))
        let alert = "  alert ask {\n    title: isOn ? \"Stop?\" : \"Start?\"\n    button \"OK\"\n  }\n\n"
        #expect(error("    Text(name)\n", members: alert) == "N0404 " + at("isOn ?", in: "", members: alert))
    }

    @Test func wordsAValueOrVerbatimTextStandInATextPlace() {
        #expect(error("    Text(\"On\")\n") == nil)
        #expect(error("    Text(verbatim(\"On\"))\n") == nil)
        #expect(error("    Text(isOn ? name : \"Off\")\n") == nil)
        #expect(error("    Text(\"Hi {name}\")\n") == nil)
    }

    @Test func anInterpolationOutsideATextPlaceIsN1201AtItsFirstBrace() {
        let compared = "    if name == \"Hi {name}\" {\n      Text(name)\n    }\n"
        #expect(error(compared) == "N1201 " + at("{name}\"", in: compared))
        let state = "  state greeting: string plain = \"Hi {name}\"\n\n"
        #expect(error("    Text(greeting)\n", members: state) == "N1201 " + at("{name}", in: "", members: state))
        let button = "  alert ask {\n    title: \"Hello\"\n    button \"Hi {name}\"\n  }\n\n"
        #expect(error("    Text(name)\n", members: button) == nil)
        let unknown = "  alert ask {\n    title: \"Hello\"\n    button \"Hi {nme}\"\n  }\n\n"
        #expect(error("    Text(name)\n", members: unknown) == "N0407 " + at("nme", in: "", members: unknown))
    }
}
