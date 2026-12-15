import Testing
@testable import NamusSyntax

/// The tree a file reads into: one node for each production of chapter 5, holding its tokens in order.
struct ParserTreeTests {
    @Test func aScreenHoldsItsParametersAndMembers() {
        #expect(shape(of: "screen Home() {\n  title: \"Home\"\n}\n")
            == "file(screenDeclaration(parameters memberBlock(property(literalExpression))))")
    }

    @Test func aStateHoldsItsTypeWithARefinementAndItsInitialValue() {
        #expect(shape(of: "screen Cart() {\n  state quantity: integer in 1...20 plain = 1\n}\n")
            == "file(screenDeclaration(parameters memberBlock(stateMember(typeSpec(type refinement(signedNumber "
            + "signedNumber)) literalExpression))))")
    }

    @Test func aSourceMayLeaveItsTypeOut() {
        // B1: the source's endpoint gives its type (5.4, 8.8.6); a type that is written is read as before.
        #expect(shape(of: "screen A() {\n  source items = shop.items()\n}\n")
            == "file(screenDeclaration(parameters memberBlock(sourceMember("
            + "callExpression(memberExpression(nameExpression) arguments)))))")
        #expect(shape(of: "screen A() {\n  source items: loadable<list<Item>> = shop.items()\n}\n")
            == "file(screenDeclaration(parameters memberBlock(sourceMember("
            + "typeSpec(type(typeArguments(type(typeArguments(type))))) "
            + "callExpression(memberExpression(nameExpression) arguments)))))")
    }

    @Test func aLibraryFileHoldsRecordsEnumerationsAndFunctions() {
        let text = """
            type Product {
              id: id plain
              price: money? plain
            }

            enum Delivery {
              case sent
              case failed(reason: ErrorKind)
            }

            func discounted(price: money, off: decimal) -> money {
              return money(price.amount * (1 - off), price.currency)
            }

            """
        #expect(shape(of: text) == "file("
            + "recordDeclaration(fieldBlock(field(typeSpec(type)) field(typeSpec(type)))) "
            + "enumDeclaration(caseBlock(enumCase enumCase(payloadFields(field(typeSpec(type)))))) "
            + "functionDeclaration(parameters(parameter(typeSpec(type)) parameter(typeSpec(type))) typeSpec(type) "
            + "functionBlock(returnStatement(callExpression(nameExpression arguments("
            + "argument(binaryExpression(memberExpression(nameExpression) "
            + "parenthesizedExpression(binaryExpression(literalExpression nameExpression)))) "
            + "argument(memberExpression(nameExpression))))))))")
    }

    @Test func aViewCallHoldsItsBlockAndAModifierOnTheNextLine() {
        let text = "component Card() {\n  VStack {\n    Text(\"a\")\n      .padding(.small)\n  }\n}\n"
        #expect(shape(of: text) == "file(componentDeclaration(parameters memberBlock(viewCall(callee callBlock("
            + "viewCall(callee arguments(argument(literalExpression)) "
            + "modifier(arguments(argument(implicitMemberExpression)))))))))")
    }

    @Test func aMatchHoldsItsArmsAndTheirPatterns() {
        let text = """
            component Status(delivery: Delivery plain) {
              match delivery {
                case .sent, .failed(reason) => Text("Sent")
                case _ => {}
              }
            }

            """
        #expect(shape(of: text) == "file(componentDeclaration(parameters(parameter(typeSpec(type))) memberBlock("
            + "matchStatement(nameExpression armBlock("
            + "matchArm(pattern pattern(patternNames) "
            + "armBody(viewCall(callee arguments(argument(literalExpression))))) "
            + "matchArm(pattern armBody))))))")
    }

    @Test func anActionHoldsItsStatementsAndEffects() {
        let text = """
            screen Shop() {
              action add() {
                do {
                  let receipt = try await shop.add(count: 1)
                } catch {
                  alert.show(failed)
                }
              }
            }

            """
        #expect(shape(of: text) == "file(screenDeclaration(parameters memberBlock(actionMember(parameters block("
            + "doStatement(block(letStatement(effectCall(callExpression(memberExpression(nameExpression) "
            + "arguments(argument(literalExpression)))))) "
            + "block(expressionStatement(callExpression(memberExpression(nameExpression) "
            + "arguments(argument(nameExpression)))))))))))")
    }

    @Test func eachEffectWordOfARunStartsAnEffectCallInsideTheOneBefore() {
        let text = "screen A() {\n  action go() {\n    let x = try await await f()\n  }\n}\n"
        let tree = parsed(text)
        #expect(shape(tree.root) == "file(screenDeclaration(parameters memberBlock(actionMember(parameters block("
            + "letStatement(effectCall(effectCall(callExpression(nameExpression arguments)))))))))")
        #expect(tree.errors.map { "\($0.code)" } == ["N1039"])
    }

    @Test func anElseIfIsAnIfInsideTheElse() {
        let text = """
            func sign(a: integer) -> integer {
              if a > 0 {
                return 1
              } else if a < 0 {
                return -1
              } else {
                return 0
              }
            }

            """
        #expect(shape(of: text) == "file(functionDeclaration(parameters(parameter(typeSpec(type))) typeSpec(type) "
            + "functionBlock(ifStatement(binaryExpression(nameExpression literalExpression) "
            + "block(returnStatement(literalExpression)) "
            + "ifStatement(binaryExpression(nameExpression literalExpression) "
            + "block(returnStatement(prefixExpression(literalExpression))) "
            + "block(returnStatement(literalExpression)))))))")
    }

    @Test func theSpecsWholeFilesReadWithNoErrorButItsLexicalAndSyntaxCounterExamples() throws {
        // Every code block of the draft that holds a whole file, from the tour to the appendices, reads with no
        // error, apart from a counter-example of a lexical or syntax code, which is a vector of its own (12.1.1).
        // A whole file starts with a declaration's word and ends with the `}` of its last declaration; a block
        // that shows only a declaration's head, as 6.5 does, is not one.
        let codes = Set((DiagnosticCode.sourceText + DiagnosticCode.syntax).map(\.description))
        let starts = Set(Keyword.allCases.filter {
            $0.positions.contains(.declarationStart) || $0.positions.contains(.packageManifest)
        }.map(\.rawValue))
        let files = try Specification.codeBlocksWithTheLineAfter().filter {
            starts.contains(String($0.text.prefix { $0.isLetter })) && $0.text.hasSuffix("}")
        }
        let examples = files.filter { !codes.contains(String($0.lineAfter.prefix(5))) }
        #expect(examples.count >= 80)
        for example in examples {
            let tree = parsed(example.text + "\n", path: "Example.nms")
            #expect(tree.errors.isEmpty, "\(tree.errors.map(\.message)) in \(example.text)")
            #expect(tree.printed == Array((example.text + "\n").utf8))
        }
    }
}

/// What reading gives for a file with errors: the first error by detection point (4.6, 5.12), a whole tree all the
/// same, and the value checks only when the file reads.
struct ParserErrorTests {
    @Test func aBrokenMemberLeavesTheNextOneRead() {
        let tree = parsed("screen Shop() {\n  state count integer plain = 0\n  state other: integer plain = 1\n}\n")
        #expect(tree.firstError.map(written) == "N1030@30..<37")
        #expect(tree.errors.count == 1)
        #expect(shape(tree.root) == "file(screenDeclaration(parameters memberBlock("
            + "stateMember(typeSpec(type) literalExpression) stateMember(typeSpec(type) literalExpression))))")
    }

    @Test func theTokensOfABrokenMemberStandInAnErrorNode() {
        let tree = parsed("screen Shop() {\n  state 5: integer plain = 0\n  state other: integer plain = 1\n}\n")
        #expect(tree.firstError.map(written) == "N1030@24..<25")
        #expect(shape(tree.root) == "file(screenDeclaration(parameters memberBlock(error "
            + "stateMember(typeSpec(type) literalExpression))))")
    }

    @Test func aBracketStillOpenAtTheEndIsTheOnlyError() {
        // 4.7: the parser also fails at the end of the file, but reaching the end of the tokens before the
        // lexer's stop point is no syntax error.
        let tree = parsed("screen Cart() {\n  state quantity: integer plain = 1\n")
        #expect(tree.errors.map(written) == ["N1022@14..<15"])
    }

    @Test func valueChecksAreReportedOnlyForAFileThatReads() {
        let reads = parsed("screen Shop() {\n  state big: integer plain = 9007199254740993\n}\n")
        #expect(reads.errors.isEmpty)
        #expect(reads.diagnostics.map(written) == ["N1021@45..<61"])
        let broken = parsed("screen Shop() {\n  state big: integer plain = 9007199254740993\n  5\n}\n")
        #expect(broken.diagnostics.map(\.code) == [.unexpectedToken])
    }

    @Test(arguments: [
        // A declaration's start takes only its keywords, so a hard keyword there is N1030 (5.12, step 4).
        ("screen A() {}\nfor B() {}\n", "N1030@14..<17"),
        // Two declarations on one line.
        ("screen A() {} screen B() {}\n", "N1036@14..<20"),
        // `persist` needs `state` next; the place takes no Identifier.
        ("screen A() {\n  persist for: integer\n}\n", "N1030@23..<26"),
        // An entry's word takes a name next, so a hard keyword there is N1016.
        ("screen A() {\n  title for\n}\n", "N1016@21..<24"),
        // `toolbar` needs `{` next; `foo` is the first token no row of the member table accepts.
        ("screen A() {\n  toolbar foo {\n  }\n}\n", "N1030@23..<26"),
        // A root view is written bare: `body {` at the start of a member is N1051 at `body` (5.11).
        ("screen A() {\n  body {\n    Text(\"a\")\n  }\n}\n", "N1051@15..<19"),
        ("screen A() {\n  title: \"A\"\n  gen @sha256:\(String(repeating: "0f", count: 32)) {\n"
            + "    body {\n    }\n  }\n}\n", "N1051@111..<115"),
        // In a block of views the member table doesn't apply: `body` is a slot placement, and `{` can't follow it.
        ("screen A() {\n  VStack {\n    body {\n    }\n  }\n}\n", "N1030@33..<34"),
        // A source's name is followed by `=`, or by `:` and its type.
        ("screen A() {\n  source items shop.items()\n}\n", "N1030@28..<32"),
        // A function's statement never starts with a name.
        ("func f() -> integer {\n  x = 1\n}\n", "N1030@24..<25"),
        ("func f() -> integer {\n  await g()\n}\n", "N1030@24..<29"),
        // A line that starts with `.` in a list of fields, which is neither a view nor a member block.
        ("type T {\n  a: integer plain\n  .b\n}\n", "N1031@30..<31"),
        // N1043 is found at the token after the callee; that a modifier follows on the next line doesn't change it.
        ("component M() {\n  VStack {\n    ProgressView\n      .padding(.small)\n  }\n}\n", "N1043@31..<43"),
        // `try` inside an expression.
        ("screen A() {\n  action go() {\n    count = f(try g())\n  }\n}\n", "N1039@43..<46"),
        // A conditional can't break after `?`, which ends a statement (4.7): the NEWLINE is what the parser
        // can't accept, and the `}` after it is no token that step 1 looks at.
        ("func f(a: bool) -> bool {\n  return a ? true : false ?\n}\n", "N1030@53..<54")
    ])
    func theFirstErrorIsTheOneTheStepsOf512Give(text: String, error: String) {
        #expect(firstSyntaxError(text) == error)
    }

    @Test(arguments: [
        // A17: a lowercase name after `.` ends a line, and step 1 of 5.12 looks at the line after it (the vectors
        // N1038-line-after-a-lowercase-name, N1032-brace-after-a-lowercase-name and
        // N1031-operator-after-a-lowercase-name).
        ("component Card() {\n  VStack {\n    content.padding\n      .padding(.small)\n  }\n}\n", "N1038@56..<57"),
        ("component Card() {\n  VStack {\n    content.padding\n    { }\n  }\n}\n", "N1032@54..<55"),
        ("component Card() {\n  VStack {\n    content.padding\n      + 1\n  }\n}\n", "N1031@56..<57"),
        // A25 keeps A17's rule: an effect's two names end a line, and the next line starts with `.`.
        ("screen A() {\n  VStack {\n    navigate.back\n      .padding(.small)\n  }\n}\n", "N1038@48..<49"),
        // An operand expected at a line end (a conditional can't break after `?`, 4.7), before a line that
        // starts with `+`.
        ("func f(a: bool) -> integer {\n  return a ?\n    + 1\n}\n", "N1031@46..<47")
    ])
    func anErrorFoundByLookingThroughALineEndIsRecordedOnce(text: String, error: String) {
        // The item that starts the next line finds the same error again; it is one mistake.
        #expect(parsed(text).errors.map(written) == [error])
    }

    @Test(arguments: BuiltInEffect.allCases)
    func aBuiltInEffectWhereAViewGoesIsN1052WithTheSpanOfItsTwoNames(effect: BuiltInEffect) {
        // A25: a callee of exactly two names that name a built-in effect (8.11.2); the call starts at offset 28.
        let text = "screen A() {\n  VStack {\n    \(effect.rawValue)()\n  }\n}\n"
        #expect(firstSyntaxError(text) == "N1052@28..<\(28 + effect.rawValue.utf8.count)")
    }

    @Test func anEffectWhereAViewGoesSaysWhereItRuns() throws {
        let error = try #require(parsed("screen A() {\n  Button(\"Back\") {\n    navigate.back()\n  }\n}\n").firstError)
        #expect(error.code == .effectInView)
        #expect(error.message == "`navigate.back` is an effect, and an effect runs in an action, from an event, not in "
            + "a view. Write it in an `on` handler of the call, as in `Button(\"…\") { on tap { navigate.back(…) } }`.")
    }

    @Test func aStrayModifierInAViewSaysThatACallThereMayBeAnEffect() throws {
        // 5.12: in A17's place, N1038's message says where an effect or an endpoint call goes.
        let text = "screen A() {\n  Button(\"Add\") {\n    calendar.add(title: \"Dentist\")\n  }\n}\n"
        let error = try #require(parsed(text).firstError)
        #expect(error.code == .strayModifier)
        #expect(error.message == "`add` after `.` is no component, and a modifier follows only a component call. "
            + "A slot is drawn by its name alone. If `calendar.add(…)` is an effect or an endpoint call, it runs from "
            + "an event: write it in an `on` handler, such as `on tap { … }`.")
    }

    @Test(arguments: [
        // A token after the effect call (5.7).
        "screen A() {\n  action go() {\n    total = await shop.total() ?? total\n  }\n}\n",
        // An effect word inside an expression.
        "screen A() {\n  action go() {\n    count = f(await g())\n  }\n}\n"
    ])
    func anEffectCallInsideMoreSaysThatAwaitStartsIt(text: String) throws {
        // E1: `await` alone marks a call that finishes later, so the message names `await` only.
        let error = try #require(parsed(text).firstError)
        #expect(error.code == .effectNotAlone)
        #expect(error.message
            == "An effect call stands alone, and `await` starts it. Name its result with `let`, then use it.")
    }

    @Test func readingGoesOnAfterABodyBlock() {
        // N1051 skips `body` and reads its block as views, so a later mistake is found too.
        let tree = parsed("screen A() {\n  body {\n    Text(\"a\")\n  }\n  state 5: integer plain = 0\n}\n")
        #expect(tree.errors.map(written) == ["N1051@15..<19", "N1030@48..<49"])
        #expect(shape(tree.root) == "file(screenDeclaration(parameters memberBlock(error "
            + "block(viewCall(callee arguments(argument(literalExpression)))) error)))")
    }

    @Test func theDeepestNestingAFileMayHaveReadsOnAnyThread() {
        // 64 brackets open at once is the most a file may have (4.13): one block and 63 parentheses here. A
        // test runs on a secondary thread, whose stack is small.
        let text = "func f() -> integer {\n  return " + String(repeating: "(", count: 63) + "1"
            + String(repeating: ")", count: 63) + "\n}\n"
        let tree = parsed(text)
        #expect(tree.errors.isEmpty)
        #expect(tree.printed == Array(text.utf8))
    }

    /// Files nested as deep as the parser reads on the calling thread: calls, and blocks.
    static let nestedInPlace: [String] = {
        let depth = Parser.nestingReadInPlace - 1
        let calls = "func f() -> integer {\n  return " + String(repeating: "f(", count: depth) + "1"
            + String(repeating: ")", count: depth) + "\n}\n"
        let blocks = "screen A() {\n  action go() {\n" + String(repeating: "if x {\n", count: depth - 1) + "f()\n"
            + String(repeating: "}\n", count: depth - 1) + "  }\n}\n"
        return [calls, blocks]
    }()

    @Test(arguments: nestedInPlace)
    func aFileNestedAsDeepAsTheCallingThreadTakesReads(text: String) {
        let tree = parsed(text)
        #expect(tree.errors.isEmpty)
        #expect(tree.printed == Array(text.utf8))
    }

    @Test(arguments: [
        "screen A() {\n  state: 5\n}\n",
        // `body` is an ordinary name: a property's, and an entry's word.
        "screen A() {\n  body: 5\n}\n",
        "app A {\n  body home {\n    title: \"Home\"\n  }\n}\n",
        "test \"taps\" {\n  tap Button \"Add\"\n  advance 5s\n  expect shows \"Added\", length <= 280\n}\n",
        "screen A() {\n  on refresh { try await data.reload(items) }\n}\n",
        // I1: a screen's own types after it, in its file. Which declarations a file holds is a structure check.
        "screen Order() {\n  state step: Step plain = .cart\n\n  Text(\"Order\")\n}\n\nenum Step {\n  case cart\n"
            + "  case paid\n}\n\ntype Line {\n  id: id plain\n}\n",
        // E1: `await` alone, as a statement and as the value of a `let`.
        "screen A() {\n  on refresh { await data.reload(items) }\n}\n",
        "screen A() {\n  action go() {\n    let total = await shop.total()\n  }\n}\n",
        "screen A(line: CartLine plain) {\n  action bump() {\n    line = line.with(quantity: 2)\n  }\n}\n",
        "func f(xs: list<list<integer>>, m: map<string, list<integer>>?) -> integer {\n  return 0\n}\n"
    ])
    func aFileThatTheGrammarAcceptsReads(text: String) {
        let path = text.hasPrefix("test") ? "A.test.nms" : "A.nms"
        #expect(parsed(text, path: path).errors.map(written) == [])
    }
}
