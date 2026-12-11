/// Why a formula's text was refused.
struct FormulaSyntaxError: Error, Hashable, Sendable {
    /// Whether the text breaks the grammar or the limits.
    enum Kind: Hashable, Sendable {
        case syntax
        case tooComplex
        case unknownFunction
    }

    let kind: Kind
    let message: String
    /// Where in the formula the problem is, in Unicode scalars from its start: the token the parser stopped at, or
    /// the formula's length when it ended too soon; nil when the whole formula is the problem, as when it's too long.
    var offset: Int?
}

/// Reads a formula's text into its syntax tree, by the grammar:
///
/// ```
/// formula        = conditional ;
/// conditional    = coalesce [ "?" formula ":" formula ] ;
/// coalesce       = or { "??" or } ;
/// or             = and { "||" and } ;
/// and            = equality { "&&" equality } ;
/// equality       = comparison { ( "==" | "!=" ) comparison } ;
/// comparison     = additive { ( "<" | "<=" | ">" | ">=" ) additive } ;
/// additive       = multiplicative { ( "+" | "-" ) multiplicative } ;
/// multiplicative = unary { ( "*" | "/" | "%" ) unary } ;
/// unary          = [ "!" | "-" ] postfix ;
/// postfix        = primary { "." name | "[" formula "]" } ;
/// primary        = number | string | "true" | "false" | "null" | name | call | "(" formula ")" ;
/// call           = function "(" [ formula { "," formula } ] ")" ;
/// ```
///
/// Outside string literals only ASCII is allowed, and the only space is the space character. The parser counts
/// syntax nodes and nesting as it goes, so text past the limits is refused before it can use the stack.
struct FormulaParser {
    private let limits: Limits
    private var tokens: [Token] = []
    /// Where each token starts, in Unicode scalars from the formula's start.
    private var starts: [Int] = []
    /// The formula's length, in Unicode scalars.
    private var length = 0
    private var position = 0
    private var nodeCount = 0
    private var depth = 0

    init(limits: Limits) {
        self.limits = limits
    }

    /// The syntax of `source`.
    mutating func parse(_ source: String) throws(FormulaSyntaxError) -> FormulaSyntax {
        guard !source.isEmpty else { throw FormulaSyntaxError(kind: .syntax, message: "A formula can't be empty.") }
        guard source.unicodeScalars.count <= limits.formulaLength else {
            throw FormulaSyntaxError(
                kind: .tooComplex,
                message: "A formula has at most \(limits.formulaLength) characters; move logic into state or split it."
            )
        }
        (tokens, starts) = try Self.tokenizeWithStarts(source)
        length = source.unicodeScalars.count
        position = 0
        nodeCount = 0
        depth = 0
        do throws(FormulaSyntaxError) {
            let syntax = try formula()
            guard position == tokens.count else {
                throw FormulaSyntaxError(
                    kind: .syntax,
                    message: "Unexpected \(describe(tokens[position])) after the formula."
                )
            }
            return syntax
        } catch {
            var located = error
            located.offset = located.offset ?? (position < starts.count ? starts[position] : length)
            throw located
        }
    }

    // MARK: Grammar

    private mutating func formula() throws(FormulaSyntaxError) -> FormulaSyntax {
        depth += 1
        defer { depth -= 1 }
        guard depth <= limits.formulaDepth else {
            throw FormulaSyntaxError(kind: .tooComplex, message: "A formula nests at most \(limits.formulaDepth) deep.")
        }
        let condition = try coalesce()
        guard take("?") else { return condition }
        let then = try formula()
        guard take(":") else { throw expected("':' in a conditional") }
        let otherwise = try formula()
        return try node(.conditional(condition, then, otherwise))
    }

    /// The binary operators by precedence, loosest first: each level's operands are the next level's.
    private static let levels: [Set<String>] = [
        ["??"], ["||"], ["&&"], ["==", "!="], ["<", "<=", ">", ">="], ["+", "-"], ["*", "/", "%"]
    ]

    private mutating func coalesce() throws(FormulaSyntaxError) -> FormulaSyntax {
        try binary(level: 0)
    }

    /// A chain of left-associative operators of one precedence level.
    private mutating func binary(level: Int) throws(FormulaSyntaxError) -> FormulaSyntax {
        guard level < Self.levels.count else { return try unary() }
        var lhs = try binary(level: level + 1)
        while case .symbol(let symbol)? = peek, Self.levels[level].contains(symbol),
              let binary = FormulaSyntax.BinaryOperator(rawValue: symbol) {
            position += 1
            let rhs = try self.binary(level: level + 1)
            lhs = try node(.binary(binary, lhs, rhs))
        }
        return lhs
    }

    private mutating func unary() throws(FormulaSyntaxError) -> FormulaSyntax {
        let prefix: FormulaSyntax.UnaryOperator? = take("!") ? .not : take("-") ? .negate : nil
        guard let prefix else { return try postfix() }
        depth += 1
        defer { depth -= 1 }
        guard depth <= limits.formulaDepth else {
            throw FormulaSyntaxError(kind: .tooComplex, message: "A formula nests at most \(limits.formulaDepth) deep.")
        }
        return try node(.unary(prefix, try unary()))
    }

    private mutating func postfix() throws(FormulaSyntaxError) -> FormulaSyntax {
        var base = try primary()
        while true {
            if take(".") {
                guard case .name(let member)? = peek else { throw expected("a name after '.'") }
                position += 1
                base = try node(.member(base, member))
            } else if take("[") {
                let index = try formula()
                guard take("]") else { throw expected("']'") }
                base = try node(.index(base, index))
            } else {
                return base
            }
        }
    }

    private mutating func primary() throws(FormulaSyntaxError) -> FormulaSyntax {
        guard let token = peek else { throw expected("a value") }
        // A problem with the token itself, such as a function's name, is placed at its start.
        let start = starts[position]
        position += 1
        switch token {
        case .integer(let value): return try node(.integer(value))
        case .number(let text): return try node(.number(text))
        case .string(let text): return try node(.string(text))
        case .name("true"): return try node(.bool(true))
        case .name("false"): return try node(.bool(false))
        case .name("null"): return try node(.null)
        case .name(let name):
            guard take("(") else { return try node(.name(name)) }
            guard let function = FormulaFunction(name: name) else {
                throw FormulaSyntaxError(
                    kind: .unknownFunction,
                    message: "'\(name)' isn't a function. The functions are: "
                        + FormulaFunction.allCases.map(\.name).joined(separator: ", ") + ".",
                    offset: start
                )
            }
            var arguments: [FormulaSyntax] = []
            if !take(")") {
                repeat { arguments.append(try formula()) } while take(",")
                guard take(")") else { throw expected("')' after the arguments") }
            }
            guard function.arities.contains(arguments.count) else {
                throw FormulaSyntaxError(
                    kind: .syntax,
                    message: "\(name) takes \(Self.describe(function.arities)) arguments, not \(arguments.count).",
                    offset: start
                )
            }
            return try node(.call(function, arguments))
        case .symbol("("):
            let inner = try formula()
            guard take(")") else { throw expected("')'") }
            return inner
        case .symbol(let symbol):
            throw FormulaSyntaxError(kind: .syntax, message: "Unexpected '\(symbol)'.", offset: start)
        }
    }

    // MARK: Helpers

    private var peek: Token? { position < tokens.count ? tokens[position] : nil }

    private mutating func take(_ symbol: String) -> Bool {
        guard case .symbol(symbol)? = peek else { return false }
        position += 1
        return true
    }

    private mutating func node(_ syntax: FormulaSyntax) throws(FormulaSyntaxError) -> FormulaSyntax {
        nodeCount += 1
        guard nodeCount <= limits.formulaNodes else {
            throw FormulaSyntaxError(
                kind: .tooComplex,
                message: "A formula has at most \(limits.formulaNodes) parts; move logic into state or split it."
            )
        }
        return syntax
    }

    private func expected(_ what: String) -> FormulaSyntaxError {
        let found = peek.map(describe) ?? "the end"
        return FormulaSyntaxError(kind: .syntax, message: "Expected \(what), found \(found).")
    }

    private func describe(_ token: Token) -> String {
        switch token {
        case .integer(let value): "the number \(value)"
        case .number(let text): "the number \(text)"
        case .string: "a string"
        case .name(let name): "'\(name)'"
        case .symbol(let symbol): "'\(symbol)'"
        }
    }

    private static func describe(_ range: ClosedRange<Int>) -> String {
        range.lowerBound == range.upperBound ? "\(range.lowerBound)" : "\(range.lowerBound) or \(range.upperBound)"
    }
}
