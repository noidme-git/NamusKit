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
        tokens = try Self.tokenize(source)
        position = 0
        nodeCount = 0
        depth = 0
        let syntax = try formula()
        guard position == tokens.count else {
            throw FormulaSyntaxError(
                kind: .syntax,
                message: "Unexpected \(describe(tokens[position])) after the formula."
            )
        }
        return syntax
    }

    // MARK: Tokens

    enum Token: Hashable {
        case integer(Int)
        case number(String)
        case string(String)
        case name(String)
        case symbol(String)
    }

    /// The symbols, longest first so `??` is read before `?`.
    private static let symbols = [
        "??", "||", "&&", "==", "!=", "<=", ">=", "?", ":", "<", ">", "+", "-", "*", "/", "%", "!", ".", "[", "]",
        "(", ")", ","
    ]

    static func tokenize(_ source: String) throws(FormulaSyntaxError) -> [Token] {
        let scalars = Array(source.unicodeScalars)
        var tokens: [Token] = []
        var index = 0
        func fail(_ message: String) -> FormulaSyntaxError { FormulaSyntaxError(kind: .syntax, message: message) }
        while index < scalars.count {
            let scalar = scalars[index]
            if scalar == " " {
                index += 1
            } else if scalar == "'" || scalar == "\"" {
                // A string is single- or double-quoted, and closes with the quote it opened with.
                let quote = scalar
                var text = ""
                index += 1
                var closed = false
                while index < scalars.count {
                    let next = scalars[index]
                    if next == quote {
                        closed = true
                        index += 1
                        break
                    }
                    if next.value < 0x20 || next.value == 0x7F {
                        throw fail("A string literal can't hold a control character.")
                    }
                    if next == "\\" {
                        guard index + 1 < scalars.count, [quote, "\\"].contains(scalars[index + 1]) else {
                            throw fail("In a string literal, a backslash escapes only a quote or a backslash.")
                        }
                        text.unicodeScalars.append(scalars[index + 1])
                        index += 2
                    } else {
                        text.unicodeScalars.append(next)
                        index += 1
                    }
                }
                guard closed else { throw fail("A string literal isn't closed with \(Character(quote)).") }
                tokens.append(.string(text))
            } else if scalar.isASCII, ASCII.isDigit(UInt8(scalar.value)) {
                var end = index
                while end < scalars.count, scalars[end].isASCII, ASCII.isDigit(UInt8(scalars[end].value)) { end += 1 }
                var isInteger = true
                if end + 1 < scalars.count, scalars[end] == ".", scalars[end + 1].isASCII,
                   ASCII.isDigit(UInt8(scalars[end + 1].value)) {
                    isInteger = false
                    end += 1
                    while end < scalars.count, scalars[end].isASCII, ASCII.isDigit(UInt8(scalars[end].value)) {
                        end += 1
                    }
                }
                let text = String(String.UnicodeScalarView(scalars[index..<end]))
                guard text.count <= 18 else { throw fail("A number in a formula has at most 18 digits.") }
                if isInteger {
                    guard let value = Int(text) else { throw fail("The number \(text) is too large.") }
                    tokens.append(.integer(value))
                } else {
                    tokens.append(.number(text))
                }
                index = end
            } else if scalar.isASCII, ASCII.isLetter(UInt8(scalar.value)) {
                var end = index
                while end < scalars.count, scalars[end].isASCII, ASCII.isLetterOrDigit(UInt8(scalars[end].value)) {
                    end += 1
                }
                let name = String(String.UnicodeScalarView(scalars[index..<end]))
                guard name.utf8.count <= Identifier.maximumLength else {
                    throw fail("A name has at most 48 characters.")
                }
                tokens.append(.name(name))
                index = end
            } else {
                let rest = String(String.UnicodeScalarView(scalars[index..<min(index + 2, scalars.count)]))
                guard let symbol = symbols.first(where: { rest.hasPrefix($0) }) else {
                    if !scalar.isASCII { throw fail("Outside string literals, a formula is ASCII only.") }
                    throw fail(
                        "A formula can't hold '\(scalar.isASCII && scalar.value >= 0x20 ? String(scalar) : "?")'."
                    )
                }
                tokens.append(.symbol(symbol))
                index += symbol.unicodeScalars.count
            }
        }
        return tokens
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
            guard let function = FormulaFunction(rawValue: name) else {
                throw FormulaSyntaxError(
                    kind: .unknownFunction,
                    message: "'\(name)' isn't a function. The functions are: "
                        + FormulaFunction.allCases.map(\.rawValue).joined(separator: ", ") + "."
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
                    message: "\(name) takes \(Self.describe(function.arities)) arguments, not \(arguments.count)."
                )
            }
            return try node(.call(function, arguments))
        case .symbol("("):
            let inner = try formula()
            guard take(")") else { throw expected("')'") }
            return inner
        case .symbol(let symbol):
            throw FormulaSyntaxError(kind: .syntax, message: "Unexpected '\(symbol)'.")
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
