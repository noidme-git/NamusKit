import Testing
@testable import NamusCheck

/// Modifiers (spec 8.9.3): keyed, so a second one of a name is N1104; at least one argument where the row asks for
/// it; and the bounds of the IR, which step 5 finds.
struct ModifierTests {
    /// The corpus project with a screen `Pad` whose body is `Text("Hello")` with `modifiers`, one per line.
    private func pad(_ modifiers: String...) -> [String: String] {
        let lines = modifiers.map { "      \($0)\n" }.joined()
        return withCorpus(["Pad.nms": "screen Pad() {\n  body {\n    Text(\"Hello\")\n\(lines)  }\n}\n"])
    }

    @Test func aSecondModifierOfOneNameIsN1104AtItsName() {
        #expect(firstError(pad(".padding(.small)", ".padding(.large)")) == "N1104 Pad.nms 5:8")
        #expect(firstError(pad(".disabled(true)", ".padding(.small)", ".disabled(false)")) == "N1104 Pad.nms 6:8")
    }

    @Test func aModifierThatTakesAtLeastOneArgumentGivenNoneIsN0403AtItsClosingParenthesis() {
        #expect(firstError(pad(".frame()")) == "N0403 Pad.nms 4:14")
        #expect(firstError(pad(".a11y()")) == "N0403 Pad.nms 4:13")
        #expect(firstError(pad(".frame(width: .fill)", ".a11y(label: \"Hello\")")) == nil)
    }

    @Test func aSortPriorityOutsideItsBoundsIsN0110AtTheValue() {
        #expect(firstError(pad(".a11y(isHeader: true, sortPriority: 101)")) == "N0110 Pad.nms 4:43")
        #expect(firstError(pad(".a11y(sortPriority: -101)")) == "N0110 Pad.nms 4:27")
        #expect(firstError(pad(".a11y(sortPriority: -100)")) == nil)
    }

    @Test func theBoundsOfAModifierAreFoundAtStep5() {
        var files = pad(".a11y(sortPriority: 101)")
        files["Zed.nms"] = "screen Zed() {\n  body {\n    Text(cuont)\n  }\n}\n"
        #expect(firstError(files) == "N0407 Zed.nms 3:10")
    }

    @Test func anEdgesListOfNoneOrMoreThanSixIsN0110AndOneWithACaseTwiceN0109() {
        #expect(firstError(pad(".padding(.small, edges: [])")) == "N0110 Pad.nms 4:31")
        let seven = "[.top, .bottom, .leading, .trailing, .horizontal, .vertical, .top]"
        #expect(firstError(pad(".padding(.small, edges: \(seven))")) == "N0110 Pad.nms 4:31")
        #expect(firstError(pad(".padding(.small, edges: [.top, .top])")) == "N0109 Pad.nms 4:31")
        #expect(firstError(pad(".padding(.small, edges: [.top, .bottom])")) == nil)
    }

    @Test func anIDThatIsNotAnIdentifierIsN0109AtTheValue() {
        #expect(firstError(pad(".id(\"hello world\")")) == "N0109 Pad.nms 4:11")
        #expect(firstError(pad(".id(\"greeting\")")) == nil)
    }
}
