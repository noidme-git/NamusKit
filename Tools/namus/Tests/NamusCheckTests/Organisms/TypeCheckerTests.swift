import Foundation
import Testing
@testable import NamusCheck

/// Types (spec 8.5): literals that adapt, operators, constants, narrowing and refinements, with the steps of 8.1
/// that their errors count at, and expressions of any height checked without running out of stack or time.
struct TypeCheckerTests {
    /// A project of the corpus with the screen `name`, whose members are `members` and whose body is `body`.
    private func screen(_ name: String, _ members: String, body: String = "    Text(\"Some\")\n") -> [String: String] {
        withCorpus(["\(name).nms": "screen \(name)() {\n\(members)\n\n  body {\n\(body)  }\n}\n"])
    }

    @Test func anIntegerLiteralAdaptsToADecimalPlace() {
        #expect(firstError(screen("Price", "  state price: decimal plain = 2")) == nil)
    }

    @Test func aDecimalLiteralInAnIntegerPlaceIsN0401AtIt() {
        #expect(firstError(screen("Price", "  state count: integer plain = 2.5")) == "N0401 Price.nms 2:32")
    }

    @Test func aStatesInitialValueThatIsNoConstantIsN0415() {
        #expect(firstError(screen("Twice", "  state count: integer plain = 1 + 1")) == "N0415 Twice.nms 2:32")
    }

    @Test func aTestProvesAnOptionalPresentInItsBlock() {
        let files = withCorpus([
            "Greeting.nms": "screen Greeting(name: string? plain) {\n  body {\n    VStack {\n      if name != null {\n"
                + "        Text(name)\n      }\n      Text(name ?? \"friend\")\n    }\n  }\n}\n"
        ])
        #expect(firstError(files) == nil)
    }

    @Test func eachOperandIsCheckedOnceSoAnErrorIsReportedOnce() {
        let body = "    if cuont + 1 > 0 {\n      Text(\"Some\")\n    }\n"
        let diagnostics = checked(screen("Tally", "  state count: integer plain = 0", body: body)).diagnostics
        #expect(diagnostics.map(written) == ["N0407 Tally.nms 5:8"])
    }

    @Test func aStep5ErrorCountsOnlyWhenNoFileHasAnErrorOfSteps1To3() {
        let order = "screen Order() {\n  state quantity: integer in 1...20 plain = 50\n\n  body {\n"
            + "    Text(\"Order\")\n  }\n}\n"
        let other = "screen Other(size: Sizes plain) {\n  body {\n    Text(\"Other\")\n  }\n}\n"
        #expect(firstError(withCorpus(["Order.nms": order])) == "N0417 Order.nms 2:45")
        #expect(firstError(withCorpus(["Order.nms": order, "Other.nms": other])) == "N0312 Other.nms 1:20")
    }

    @Test func aConstantWrittenToAManifestStatePastItsBoundIsN0417AtStep5() {
        let state = "\n  persist state cartCount: integer in 0...999 plain = 0\n"
        let manifest = corpusManifest.replacingOccurrences(of: "  theme: \"plain\"\n", with: "  theme: \"plain\"\n" + state)
        let files = withCorpus([
            "app.nms": manifest,
            "Cart.nms": "screen Cart() {\n  action fill() {\n    app.cartCount = 1000\n  }\n\n  body {\n"
                + "    Button(\"Fill\") {\n      on tap { fill() }\n    }\n  }\n}\n"
        ])
        #expect(firstError(files) == "N0417 Cart.nms 3:21")
    }

    @Test func aToolbarItemTakesItsPlacement() {
        let files = withCorpus([
            "Tools.nms": "screen Tools() {\n  body {\n    Text(\"Tools\")\n  }\n\n  toolbar {\n    ToolbarItem() {\n"
                + "      Text(\"Cart\")\n    }\n  }\n}\n"
        ])
        #expect(firstError(files) == "N0403 Tools.nms 7:17")
    }

    @Test(.timeLimit(.minutes(1)))
    func aLongChainIsCheckedToItsEndOnceEachLink() {
        let head = "    if count" + String(repeating: " + 1", count: 400) + " + "
        let body = head + "cuont > 0 {\n      Text(\"Some\")\n    }\n"
        let found = firstError(screen("Sum", "  state count: integer plain = 0", body: body))
        #expect(found == "N0407 Sum.nms 5:\(head.count + 1)")
    }

    @Test(.timeLimit(.minutes(1)))
    func anExpressionTallerThanAnyFormulaIsN0118AtStep5AtTheWholeExpression() {
        let body = "    if count" + String(repeating: " + 1", count: 600) + " > 0 {\n      Text(\"Some\")\n    }\n"
        let files = screen("Sum", "  state count: integer plain = 0", body: body)
        #expect(firstError(files) == "N0118 Sum.nms 5:8")
        var refused = files
        refused["Other.nms"] = "screen Other(size: Sizes plain) {\n  body {\n    Text(\"Other\")\n  }\n}\n"
        #expect(firstError(refused) == "N0312 Other.nms 1:20")
    }

    @Test func loadableAnywhereButASourcesTypeIsN0401AtTheType() {
        #expect(firstError(screen("Phase", "  state phase: loadable<integer> plain = .loading"))
            == "N0401 Phase.nms 2:16")
    }

    @Test func aLoadableInsideALoadableIsN0401AndWhatItHoldsIsNotLookedInto() {
        let files = withCorpus([
            "Nested.nms": "screen Nested() {\n  source items: loadable<loadable<Thing>> = feeds.posts()\n\n  body {\n"
                + "    Text(\"Nested\")\n  }\n}\n",
            "feeds.nms": feeds
        ])
        let diagnostics = checked(files).diagnostics
        #expect(diagnostics.first.map(written) == "N0401 Nested.nms 2:26")
        #expect(!diagnostics.contains { $0.code.description == "N0312" })
    }

    @Test func aListOfListsIsOneN1901AtTheOutermostType() {
        let files = withCorpus([
            "Grid.nms": "screen Grid(cells: list<list<list<integer>>> plain) {\n  body {\n    Text(\"Grid\")\n  }\n}\n"
        ])
        let diagnostics = checked(files).diagnostics.filter { $0.code.description == "N1901" }
        #expect(diagnostics.map(written) == ["N1901 Grid.nms 1:20"])
    }
}
