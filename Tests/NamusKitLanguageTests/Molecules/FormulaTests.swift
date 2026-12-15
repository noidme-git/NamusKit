import Foundation
import Testing
@testable import NamusKitLanguage

/// Parsing formulas: the grammar, the closed list of functions, and the limits.
@Suite struct FormulaParserTests {
    func code(_ source: String, limits: Limits = .standard) -> Diagnostic.Code? {
        do {
            _ = try Formula(parsing: source, limits: limits)
            return nil
        } catch {
            return error.diagnostics.first?.code
        }
    }

    @Test(arguments: [
        "screen.quantity + 1", "a.b[0].c", "!x && (y || z)", "x ?? 'none'", "x > 1 ? 'big' : \"small\"",
        "count(list, it.isDone)", "min(1, 2)", "-x", "money(1.50, 'EUR')", "ratio(1, 4)", "a == null", "1.25 * 4 % 3"
    ])
    func theGrammarReads(source: String) {
        #expect(code(source) == nil)
    }

    @Test(arguments: ["", "1 +", "a..b", "a[", "(a", "a b", "'open", "a = 1", "a => b", "#", "a.1"])
    func textOutsideTheGrammarIsRefused(source: String) {
        #expect(code(source) == .invalidFormula)
    }

    // Names a formula language might be expected to offer, written here only to prove the parser refuses them.
    @Test(arguments: ["eval('x')", "fetch(a)", "random()", "now()", "load(x)"])
    func onlyTheClosedListOfFunctionsIsCalled(source: String) {
        #expect(code(source) == .unknownFunction)
    }

    @Test func aFunctionTakesItsNumberOfArguments() {
        #expect(code("min(1)") == .invalidFormula)
        #expect(code("clamp(1, 2)") == .invalidFormula)
    }

    @Test func formulasAreBounded() {
        #expect(code(String(repeating: "a + ", count: 200) + "a") == .formulaTooComplex)
        #expect(code(String(repeating: "(", count: 40) + "a" + String(repeating: ")", count: 40)) == .formulaTooComplex)
        #expect(code(String(repeating: "!", count: 40) + "a") == .formulaTooComplex)
    }

    @Test func aFormulaListsThePathsItReads() throws {
        let formula = try Formula(
            parsing: "data.product.value.price != null && count(params.items, it.isDone) > screen.minimum"
        )
        #expect(Set(formula.paths) == ["data.product.value.price", "params.items", "screen.minimum"])
    }
}

/// Running formulas: values, failures that fail closed, and the step budget.
@Suite struct FormulaEvaluatorTests {
    let scope = EvaluationScope()
        .binding(.screen, to: .record([
            "quantity": .integer(2),
            "name": .string("Mug"),
            "nothing": .null,
            "items": .list([.integer(1), .integer(2), .integer(3)])
        ]))
        .binding(.settings, to: .record(["maximum": .integer(10)]))

    func evaluate(_ source: String, limits: Limits = .standard) throws(LanguageError) -> Value {
        try FormulaEvaluator(limits: limits).evaluate(Formula(parsing: source), in: scope)
    }

    @Test func arithmeticAndComparisons() throws {
        #expect(try evaluate("screen.quantity + 1") == .integer(3))
        #expect(try evaluate("min(screen.quantity * 10, settings.maximum)") == .integer(10))
        #expect(try evaluate("screen.quantity > 1 && screen.name == 'Mug'") == .bool(true))
        #expect(try evaluate("screen.quantity % 2 == 0 ? 'even' : 'odd'") == .string("even"))
    }

    @Test func aMissingValueTakesItsFallback() throws {
        #expect(try evaluate("screen.nothing ?? 'none'") == .string("none"))
        #expect(try evaluate("screen.nothing == null") == .bool(true))
    }

    @Test func listFunctionsBindEachElement() throws {
        #expect(try evaluate("count(screen.items, it > 1)") == .integer(2))
        #expect(try evaluate("filter(screen.items, it != 2)") == .list([.integer(1), .integer(3)]))
        #expect(try evaluate("sum(screen.items, it * 2)") == .integer(12))
        #expect(try evaluate("first(screen.items)") == .integer(1))
        #expect(try evaluate("screen.items[2]") == .integer(3))
    }

    /// A product of decimals past the largest exponent Foundation's decimal holds, where its arithmetic gives NaN.
    static let decimalPastItsExponent = Array(repeating: "9999999999999999.9", count: 12).joined(separator: " * ")

    @Test func ratioIsAPartOfAWhole() throws {
        #expect(try evaluate("ratio(1, 4)") == .number(0.25))
        #expect(try evaluate("ratio(money(25.00, 'EUR'), money(100.00, 'EUR'))") == .number(0.25))
        #expect(try evaluate("ratio(screen.quantity, 0)") == .null)
    }

    @Test(arguments: [
        ("screen.quantity / 0", LanguageError.FormulaFailure.divisionByZero),
        ("screen.items[9]", .indexOutOfRange),
        ("window.size", .missingValue),
        ("screen.missing + 1", .missingValue),
        ("money(1.00, 'EUR') + money(1.00, 'USD')", .currencyMismatch),
        ("ratio(money(1.00, 'EUR'), money(4.00, 'USD'))", .currencyMismatch),
        ("9007199254740991 * 9007199254740991", .overflow),
        (Self.decimalPastItsExponent, .overflow)
    ])
    func aFailureMakesTheFormulaUnavailable(source: String, failure: LanguageError.FormulaFailure) {
        #expect(throws: LanguageError.formulaUnavailable(failure)) { try evaluate(source) }
    }

    @Test func theStepBudgetBoundsTheCost() {
        var limits = Limits.standard
        limits.formulaSteps = 5
        #expect(throws: LanguageError.formulaUnavailable(.budgetExhausted)) {
            try evaluate("count(screen.items, it > 0) + count(screen.items, it > 1)", limits: limits)
        }
    }

    @Test func anUnavailableConditionIsFalse() throws {
        let evaluator = FormulaEvaluator()
        #expect(evaluator.isTrue(try Formula(parsing: "screen.quantity / 0 > 1"), in: scope) == false)
        #expect(evaluator.isTrue(try Formula(parsing: "screen.quantity > 1"), in: scope))
    }

    @Test func anElementNamedLikeAScopeCantStandInForIt() {
        let named = EvaluationScope().binding(.element("app"), to: .integer(1))
        #expect(throws: LanguageError.formulaUnavailable(.missingValue)) {
            try FormulaEvaluator().evaluate(Formula(parsing: "app"), in: named)
        }
    }
}

/// Type-checking formulas: types, narrowing, and sensitivity carried by type.
@Suite struct FormulaTypeCheckerTests {
    var table: TypeTable {
        var table = TypeTable()
        table.records["Row"] = [
            "id": .init(type: .id, isSensitive: false),
            "title": .init(type: .string, isSensitive: true),
            "note": .init(type: .optional(.string), isSensitive: false)
        ]
        table.records["#screen"] = [
            "rows": .init(type: .list(.record("Row")), isSensitive: false),
            "ids": .init(type: .list(.id), isSensitive: false),
            "query": .init(type: .string, isSensitive: true),
            "count": .init(type: .integer, isSensitive: false),
            "secretCount": .init(type: .integer, isSensitive: true),
            "secretID": .init(type: .id, isSensitive: true),
            "row": .init(type: .optional(.record("Row")), isSensitive: false)
        ]
        return table
    }

    var context: FormulaContext { FormulaContext(roots: ["screen": TypedValue(.record("#screen"))]) }

    func check(_ source: String, facts: Set<String> = []) throws -> TypedValue {
        try FormulaTypeChecker(table: table).check(Formula(parsing: source), in: context.adding(facts))
    }

    func failure(_ source: String) -> Diagnostic.Code? {
        do {
            _ = try check(source)
            return nil
        } catch let error as FormulaTypeError {
            return error.code
        } catch {
            return nil
        }
    }

    @Test func typesFollowTheOperators() throws {
        #expect(try check("screen.count + 1").type == .integer)
        #expect(try check("screen.count > 1").type == .bool)
        #expect(try check("count(screen.rows)").type == .integer)
        #expect(failure("screen.count + 'a'") == .typeMismatch)
        #expect(failure("screen.count && true") == .typeMismatch)
        #expect(failure("screen.rows.title") == .unknownName)
        #expect(failure("screen.missing") == .unknownName)
    }

    @Test func aMissingValueIsUsedOnlyWhereItsProven() throws {
        #expect(failure("screen.row.title") == .optionalNotProven)
        #expect(try check("screen.row != null && screen.row.title == 'x'").type == .bool)
        #expect(try check("screen.row.title", facts: ["screen.row"]).type == .string)
        #expect(try check("screen.row.note ?? 'none'", facts: ["screen.row"]).type == .string)
    }

    @Test func sensitivityIsCarriedByType() throws {
        #expect(try check("screen.query").isSensitive)
        #expect(try check("length(screen.query) > 3").isSensitive)
        #expect(try check("count(screen.rows, search(it.title, 'a'))").isSensitive)
        #expect(try check("screen.count").isSensitive == false)
    }

    /// A selection a sensitive value made, and everything computed from it, each of which a selection by a value
    /// that isn't sensitive leaves alone: every list function, with the sensitive value in each argument it takes
    /// (the list, the predicate, the term, the zero, the value looked for and the count), and the selections nested.
    static let selections = [
        "filter(screen.rows, it.id == screen.secretID)",
        "count(filter(screen.rows, it.id == screen.secretID))",
        "count(screen.rows, it.id == screen.secretID)",
        "isEmpty(filter(screen.rows, it.id == screen.secretID))",
        "first(filter(screen.rows, it.id == screen.secretID))",
        "last(filter(screen.rows, it.id == screen.secretID))",
        "filter(screen.rows, it.id == screen.secretID)[0]",
        "any(screen.rows, it.id == screen.secretID)",
        "all(screen.rows, it.id == screen.secretID)",
        "any(filter(screen.rows, it.id == screen.secretID), it.id == 'p-1')",
        "all(filter(screen.rows, it.id == screen.secretID), it.id == 'p-1')",
        "sum(filter(screen.rows, it.id == screen.secretID), length(it.id))",
        "sum(screen.rows, it.id == screen.secretID ? 1 : 0)",
        "sum(screen.rows, length(it.id), screen.secretCount)",
        "contains(filter(screen.ids, it == screen.secretID), 'p-1')",
        "contains(screen.ids, screen.secretID)",
        "count(filter(filter(screen.rows, it.id == screen.secretID), it.id != 'p-1'))",
        "take(filter(screen.rows, it.id == screen.secretID), 2)",
        "take(screen.rows, screen.secretCount)",
        "take(screen.rows, screen.secretCount)[0]",
        "count(take(screen.rows, screen.secretCount))",
        "isEmpty(take(screen.rows, screen.secretCount))",
        "first(take(screen.rows, screen.secretCount))",
        "filter(take(screen.rows, screen.secretCount), it.id != 'p-1')"
    ]

    @Test(arguments: selections)
    func aSelectionIsAsSensitiveAsWhatChoseIt(source: String) throws {
        #expect(try check(source).isSensitive)
        // The control: the same computation, chosen by a value that isn't sensitive.
        let control = source.replacingOccurrences(of: "screen.secretID", with: "'p-2'")
            .replacingOccurrences(of: "screen.secretCount", with: "screen.count")
        #expect(try check(control).isSensitive == false, "\(control)")
    }

    @Test func aSelectionsElementsKeepTheirOwnSensitivityApart() throws {
        let chosen = try check("filter(screen.rows, it.id == screen.secretID)")
        #expect(chosen.isSensitive)
        #expect(chosen.elementsAreSensitive == false)
        let taken = try check("take(screen.rows, screen.secretCount)")
        #expect(taken.elementsAreSensitive == false)
        // A point selection is the element the choice gives, so it's sensitive through and through.
        #expect(try check("first(filter(screen.rows, it.id == screen.secretID))").elementsAreSensitive)
    }

    @Test func aFactAboutAnOuterElementDoesntHoldInANestedPredicate() throws {
        #expect(try check("count(screen.rows, it.note != null && length(it.note) > 0)").type == .integer)
        let nested = "count(screen.rows, it.note != null && any(screen.rows, length(it.note) > 0))"
        #expect(failure(nested) == .optionalNotProven)
    }
}
