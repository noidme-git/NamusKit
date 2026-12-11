/// A formula: a pure, typed, finite expression, written in a definition as `{"=": "screen.quantity + 1"}`.
///
/// A formula reads scopes (`app`, `screen`, `params`, `data`, `settings`, `env`, and the names a list or an action
/// result brings) and computes a value, as a spreadsheet cell does. It can't change anything, call anything outside a
/// closed list of functions, loop, recurse, or reach the network, the disk, the clock or a random source, so every
/// formula ends, and a step budget bounds its cost.
///
/// Make one with ``init(parsing:limits:)``, which refuses text outside the grammar or the limits. Run one with
/// ``FormulaEvaluator``.
public struct Formula: Hashable, Sendable, CustomStringConvertible {
    /// The formula as written.
    public let source: String
    /// The parsed syntax.
    let syntax: FormulaSyntax

    /// A formula already parsed from `source`.
    init(source: String, syntax: FormulaSyntax) {
        self.source = source
        self.syntax = syntax
    }

    /// The formula as written.
    public var description: String { source }

    /// Whether two formulas are written the same way.
    public static func == (lhs: Formula, rhs: Formula) -> Bool { lhs.source == rhs.source }

    /// Hashes the formula as written.
    public func hash(into hasher: inout Hasher) { hasher.combine(source) }

    /// The paths the formula reads, such as `screen.quantity` or `data.product.value.price`, longest first; a renderer
    /// redraws what shows the formula only when one of them changes. Paths read inside a list function's predicate
    /// through `it` aren't listed: the list they come from is.
    public var paths: [String] {
        var found: Set<String> = []
        syntax.collectPaths(into: &found)
        return found.sorted { ($0.count, $0) > ($1.count, $1) }
    }
}

/// The syntax tree of a formula.
indirect enum FormulaSyntax: Hashable, Sendable {
    /// `null`.
    case null
    /// `true` or `false`.
    case bool(Bool)
    /// Digits with no decimal point.
    case integer(Int)
    /// Digits with a decimal point, kept as written so a decimal reads them exactly.
    case number(String)
    /// A string literal, its escapes decoded.
    case string(String)
    /// A name at the start of a path: a scope, or a name a list or an action brings.
    case name(String)
    /// `base.member`.
    case member(FormulaSyntax, String)
    /// `base[index]`.
    case index(FormulaSyntax, FormulaSyntax)
    /// `!x` or `-x`.
    case unary(UnaryOperator, FormulaSyntax)
    /// `a op b`.
    case binary(BinaryOperator, FormulaSyntax, FormulaSyntax)
    /// `condition ? then : else`.
    case conditional(FormulaSyntax, FormulaSyntax, FormulaSyntax)
    /// A call to a function in the closed list.
    case call(FormulaFunction, [FormulaSyntax])

    /// A prefix operator.
    enum UnaryOperator: String, Hashable, Sendable {
        case not = "!"
        case negate = "-"
    }

    /// An infix operator.
    enum BinaryOperator: String, Hashable, Sendable {
        case coalesce = "??"
        case logicalOr = "||"
        case logicalAnd = "&&"
        case equal = "=="
        case notEqual = "!="
        case less = "<"
        case lessOrEqual = "<="
        case greater = ">"
        case greaterOrEqual = ">="
        case add = "+"
        case subtract = "-"
        case multiply = "*"
        case divide = "/"
        case remainder = "%"
    }

    /// The path this syntax names, such as `data.product.value`, when it's a name followed only by members.
    var path: String? {
        switch self {
        case .name(let name): name
        case .member(let base, let member): base.path.map { "\($0).\(member)" }
        default: nil
        }
    }

    /// Adds the paths read to `paths`: whole paths, not their prefixes, and none rooted at `it`.
    func collectPaths(into paths: inout Set<String>) {
        if let path {
            if path != "it" && !path.hasPrefix("it.") { paths.insert(path) }
            return
        }
        switch self {
        case .null, .bool, .integer, .number, .string, .name: break
        case .member(let base, _): base.collectPaths(into: &paths)
        case .index(let base, let index):
            base.collectPaths(into: &paths)
            index.collectPaths(into: &paths)
        case .unary(_, let operand): operand.collectPaths(into: &paths)
        case .binary(_, let lhs, let rhs):
            lhs.collectPaths(into: &paths)
            rhs.collectPaths(into: &paths)
        case .conditional(let condition, let then, let otherwise):
            condition.collectPaths(into: &paths)
            then.collectPaths(into: &paths)
            otherwise.collectPaths(into: &paths)
        case .call(_, let arguments):
            for argument in arguments { argument.collectPaths(into: &paths) }
        }
    }
}

/// The closed list of functions a formula may call. Documents can't add to it: it's an enumeration, fixed when the kit
/// is built.
enum FormulaFunction: String, Hashable, Sendable, CaseIterable {
    // Lists
    case count, isEmpty, contains, first, last, take, filter, any, all, sum
    // Numbers
    case min, max, abs, round, floor, ceil, clamp
    // Strings, never for display
    case length, isBlank, search, startsWith
    // Money
    case price, discount
    // Dates
    case date, isBefore

    /// The numbers of arguments the function takes.
    var arities: ClosedRange<Int> {
        switch self {
        case .count: 1...2
        case .isEmpty, .first, .last, .abs, .round, .floor, .ceil, .length, .isBlank, .date: 1...1
        case .contains, .take, .filter, .any, .all, .sum, .min, .max, .search, .startsWith, .price, .discount,
             .isBefore: 2...2
        case .clamp: 3...3
        }
    }

    /// Whether the argument at `index` is evaluated once per element of the first argument, with `it` bound to it.
    func isPerElement(argument index: Int) -> Bool {
        index == 1 && [.count, .filter, .any, .all, .sum].contains(self)
    }
}
