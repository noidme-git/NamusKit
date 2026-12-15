import Foundation
import Testing
@testable import NamusCheck

/// Actions (spec 8.11): `try await` on exactly the effects that finish later (8.11.2), and the statements of 8.11.3:
/// what an assignment may write, no empty block, the shapes of an effect that finishes later, a block that runs
/// whole, which result a name reads, and lists nested at most 4 deep.
struct ActionRuleTests {
    /// A library `receipts.nms`: a record `Receipt`, and two POST endpoints, `first` and `second`, that give one.
    private static let receipts = "type Receipt {\n  count: integer plain\n}\n\n"
        + "endpoint first() -> Receipt plain {\n  backend: .api\n  method: .post\n  path: \"first\"\n}\n\n"
        + "endpoint second() -> Receipt plain {\n  backend: .api\n  method: .post\n  path: \"second\"\n}\n"

    /// The states of the screen `Act`.
    private static let states = "  state isOn: bool plain = true\n  state count: integer plain = 0\n"
        + "  state failed: bool plain = false\n\n"

    /// The text of the screen `Act`: its states, then `members`, then a body.
    private func act(_ members: String) -> String {
        "screen Act() {\n" + Self.states + members + "\n  body {\n    Text(\"{count}\")\n  }\n}\n"
    }

    /// The first error of the corpus project with the screen `Act` holding `members`, the library above, and a
    /// manifest that needs `api.send` and `permission.request`.
    private func error(_ members: String) -> String? {
        let manifest = corpusManifest.replacingOccurrences(
            of: "  theme: \"plain\"\n", with: "  theme: \"plain\"\n\n  needs api.send, permission.request\n")
        return firstError(withCorpus(["app.nms": manifest, "receipts.nms": Self.receipts, "Act.nms": act(members)]))
    }

    /// Where the `occurrence`th `needle` starts in the screen `Act` holding `members`, written as a diagnostic
    /// writes its file and position.
    private func at(_ needle: String, _ occurrence: Int = 1, in members: String) -> String {
        "Act.nms " + position(of: needle, occurrence, in: act(members))
    }

    /// An action member named `name` whose block holds `statements`.
    private func action(_ statements: String, named name: String = "run") -> String {
        "  action \(name)() {\n" + statements + "  }\n"
    }

    // MARK: - 8.11.2 Effects

    @Test func tryAwaitOnAnEffectThatFinishesAtOnceIsN1206AtTheCallee() {
        let back = action("    try await navigate.back()\n")
        #expect(error(back) == "N1206 " + at("navigate.back", in: back))
        let call = action("    isOn = false\n", named: "stop") + action("    await stop()\n")
        #expect(error(call) == "N1206 " + at("stop()", 2, in: call))
        let alert = "  alert gone {\n    title: \"Gone\"\n    button \"OK\"\n  }\n"
        let shown = alert + action("    try await alert.show(gone)\n")
        #expect(error(shown) == "N1206 " + at("alert.show", in: shown))
    }

    @Test func anEffectThatFinishesLaterWrittenWithoutTryAwaitIsN1206AtTheCallee() {
        let bare = action("    receipts.first()\n")
        #expect(error(bare) == "N1206 " + at("receipts.first", in: bare))
        let tryOnly = action("    try receipts.first()\n")
        #expect(error(tryOnly) == "N1206 " + at("receipts.first", in: tryOnly))
        let awaitOnly = action("    await permission.request(\"camera\")\n")
        #expect(error(awaitOnly) == "N1206 " + at("permission.request", in: awaitOnly))
    }

    @Test func tryWithAQuestionMarkIsD32AtTheTry() {
        let optional = action("    try? await receipts.first()\n")
        #expect(error(optional) == "N1901 " + at("try?", in: optional))
    }

    // MARK: - 8.11.3 Statements

    @Test func assigningAnythingButAStateIsN1204AtTheLeftSide() {
        let counter = "screen Counter(start: integer plain) {\n  action reset() {\n    start = 0\n  }\n\n  body {\n"
            + "    Text(\"{start}\")\n  }\n}\n"
        #expect(firstError(withCorpus(["Counter.nms": counter])) == "N1204 Counter.nms 3:5")
        let result = action("    let receipt = try await receipts.first()\n    receipt = receipt\n")
        #expect(error(result) == "N1204 " + at("receipt = receipt", in: result))
        let caught = action("    do {\n      try await receipts.first()\n    } catch problem {\n"
            + "      problem = problem\n    }\n")
        #expect(error(caught) == "N1204 " + at("problem = problem", in: caught))
    }

    @Test func aStateOfTheScreenCanBeAssignedAndReset() {
        #expect(error(action("    count = 1\n    state.reset(isOn)\n")) == nil)
    }

    @Test func anEmptyBlockOfAnActionAHandlerAButtonAnIfOrAFinallyIsN0403AtItsBrace() {
        let empty = "  action reset() {}\n"
        #expect(error(empty) == "N0403 " + at("{}", in: empty))
        let later = "screen Later() {\n  body {\n    Button(\"Later\") {\n      on tap {}\n    }\n  }\n}\n"
        #expect(firstError(withCorpus(["Later.nms": later])) == "N0403 Later.nms 4:14")
        let button = "  alert gone {\n    title: \"Gone\"\n    button \"OK\" {}\n  }\n"
        #expect(error(button) == "N0403 " + at("{}", in: button))
        let emptyIf = action("    if isOn {}\n")
        #expect(error(emptyIf) == "N0403 " + at("{}", in: emptyIf))
        let finally = action("    do {\n      try await receipts.first()\n    } catch {\n      failed = true\n"
            + "    } finally {}\n")
        #expect(error(finally) == "N0403 " + at("{}", in: finally))
    }

    @Test func aDoWithNoEffectThatFinishesLaterIsD32AtTheDo() {
        let reset = action("    do {\n      count = 0\n    } catch {\n      count = 1\n    }\n")
        #expect(error(reset) == "N1901 " + at("do {", in: reset))
        let empty = action("    do {} catch {\n      failed = true\n    }\n")
        #expect(error(empty) == "N1901 " + at("do {", in: empty))
    }

    @Test func anEffectThatFinishesLaterOutsideItsShapesIsD32AtTheTry() {
        let inIf = action("    if isOn {\n      try await receipts.first()\n    }\n")
        #expect(error(inIf) == "N1901 " + at("try", in: inIf))
        let second = action("    do {\n      try await receipts.first()\n      try await receipts.second()\n"
            + "    } catch {\n      failed = true\n    }\n")
        #expect(error(second) == "N1901 " + at("try", 2, in: second))
        let inCatch = action("    do {\n      try await receipts.first()\n    } catch {\n"
            + "      try await receipts.second()\n    }\n")
        #expect(error(inCatch) == "N1901 " + at("try", 2, in: inCatch))
        let assigned = action("    failed = try await permission.request(\"camera\")\n")
        #expect(error(assigned) == "N1901 " + at("try", in: assigned))
    }

    @Test func anEmptyCatchIsD42AtTheCatch() {
        let reload = action("    do {\n      try await receipts.first()\n    } catch {}\n")
        #expect(error(reload) == "N1901 " + at("catch", in: reload))
    }

    @Test func anIfWhoseBlockWritesWhatItsConditionReadsBeforeItsLastActionIsD33AtTheIf() {
        let flag = action("    if isOn {\n      isOn = false\n      count = count + 1\n    }\n")
        #expect(error(flag) == "N1901 " + at("if", in: flag))
        let called = action("    isOn = false\n", named: "stop")
            + action("    if isOn {\n      stop()\n      count = count + 1\n    }\n")
        #expect(error(called) == "N1901 " + at("if", in: called))
        let reset = action("    if isOn {\n      state.reset(isOn)\n      count = count + 1\n    }\n")
        #expect(error(reset) == "N1901 " + at("if", in: reset))
        let caught = action("    if isOn {\n      do {\n        try await receipts.first()\n      } catch {\n"
            + "        isOn = false\n      }\n      count = 1\n    }\n")
        #expect(error(caught) == "N1901 " + at("if", in: caught))
    }

    @Test func anIfWhoseLastActionWritesWhatItsConditionReadsIsAccepted() {
        #expect(error(action("    if isOn {\n      count = count + 1\n      isOn = false\n    }\n")) == nil)
    }

    @Test func aStatementAfterOneThatWaitsInTheBlockOfAnIfIsD43AtItsFirstToken() {
        let ping = action("    if isOn {\n      do {\n        try await receipts.first()\n      } catch {\n"
            + "        failed = true\n      }\n      count = count + 1\n    }\n")
        #expect(error(ping) == "N1901 " + at("count = count", in: ping))
        let nested = action("    if isOn {\n      if failed {\n        do {\n          try await receipts.first()\n"
            + "        } catch {\n          failed = false\n        }\n      }\n      count = count + 1\n    }\n")
        #expect(error(nested) == "N1901 " + at("count = count", in: nested))
        let called = action("    try await receipts.first()\n", named: "send")
            + action("    if isOn {\n      send()\n      count = count + 1\n    }\n")
        #expect(error(called) == "N1901 " + at("count = count", in: called))
    }

    @Test func aStatementAfterADoAtTheTopOfAnActionIsAccepted() {
        let top = action("    do {\n      try await receipts.first()\n    } catch {\n      failed = true\n    }\n"
            + "    count = count + 1\n")
        #expect(error(top) == nil)
    }

    @Test func aResultReadWhereResultIsAnotherEffectsIsD35AtTheName() {
        let nested = action("    let a = try await receipts.first()\n    count = a.count\n    do {\n"
            + "      let b = try await receipts.second()\n      count = a.count + b.count\n    } catch {\n"
            + "      failed = true\n    }\n")
        #expect(error(nested) == "N1901 " + at("a.count", 2, in: nested))
        let later = action("    let a = try await receipts.first()\n    try await receipts.second()\n"
            + "    count = a.count\n")
        #expect(error(later) == "N1901 " + at("a.count", in: later))
    }

    @Test func aCatchNameReadInTheCatchOfANestedDoIsD35AtTheName() {
        let retry = action("    do {\n      try await receipts.first()\n    } catch problem {\n"
            + "      failed = problem.kind == .offline\n      do {\n        try await receipts.second()\n"
            + "      } catch {\n        isOn = problem.kind == .refused\n      }\n    }\n")
        #expect(error(retry) == "N1901 " + at("problem.kind", 2, in: retry))
    }

    @Test func aNameReadsItsOwnValueElsewhereInANestedDo() {
        let totals = action("    let a = try await receipts.first()\n    do {\n      count = a.count\n"
            + "      try await receipts.second()\n    } catch {\n      count = a.count + 1\n    } finally {\n"
            + "      isOn = a.count > 9\n    }\n")
        #expect(error(totals) == nil)
        let after = action("    let a = try await receipts.first()\n    if isOn {\n      do {\n"
            + "        try await receipts.second()\n      } catch {\n        failed = true\n      }\n    }\n"
            + "    count = a.count\n")
        #expect(error(after) == nil)
        let recover = action("    do {\n      try await receipts.first()\n    } catch problem {\n      do {\n"
            + "        failed = problem.kind == .offline\n        try await receipts.second()\n"
            + "        isOn = problem.kind == .refused\n      } catch {\n        failed = true\n      } finally {\n"
            + "        isOn = problem.kind == .cancelled\n      }\n    }\n")
        #expect(error(recover) == nil)
    }

    @Test func aStatementThatLowersIntoAListDeeperThan4IsN0606AtItsFirstToken() {
        let ask = action("    try await permission.request(\"camera\")\n"
            + "    try await permission.request(\"microphone\")\n    try await permission.request(\"location\")\n"
            + "    try await permission.request(\"contacts\")\n    isOn = true\n")
        #expect(error(ask) == "N0606 " + at("isOn = true", in: ask))
        let caught = action("    try await receipts.first()\n    try await receipts.first()\n"
            + "    try await receipts.first()\n    do {\n      try await receipts.second()\n    } catch {\n"
            + "      failed = true\n    }\n")
        #expect(error(caught) == "N0606 " + at("failed = true", in: caught))
        let four = action("    try await receipts.first()\n    try await receipts.first()\n"
            + "    try await receipts.first()\n    count = 1\n    try await receipts.second()\n")
        #expect(error(four) == nil)
    }

    /// `permission.request` asks for one of the six permissions of 0.1 §8: another is N0111 at the string, found
    /// at step 5 (8.12).
    @Test func aPermissionThatIsNoneOfTheSixIsN0111AtItsString() {
        let teleport = action("    try await permission.request(\"teleport\")\n")
        #expect(error(teleport) == "N0111 " + at("\"teleport\"", in: teleport))
        #expect(error(action("    try await permission.request(\"bluetooth\")\n")) == nil)
    }

    /// Actions that call one another in a cycle never end: N0602 at the call of the cycle whose span comes first,
    /// found at step 5 (8.12). An action that calls itself is a cycle of one call.
    @Test func actionsThatCallEachOtherInACycleAreN0602AtTheFirstCall() {
        let itself = action("    run()\n")
        #expect(error(itself) == "N0602 " + at("run()", 2, in: itself))
        let cycle = action("    other()\n") + action("    isOn = true\n    run()\n", named: "other")
        #expect(error(cycle) == "N0602 " + at("other()", in: cycle))
        let chain = action("    other()\n") + action("    isOn = true\n", named: "other")
        #expect(error(chain) == nil)
    }

    @Test func aListTooDeepIsFoundAtStep5AfterTheSourceRules() {
        let deep = action("    try await receipts.first()\n    try await receipts.first()\n"
            + "    try await receipts.first()\n    try await receipts.first()\n    isOn = true\n")
        let unknown = action("    cuont = 1\n", named: "other")
        #expect(error(deep + unknown) == "N0407 " + at("cuont", in: deep + unknown))
    }
}
