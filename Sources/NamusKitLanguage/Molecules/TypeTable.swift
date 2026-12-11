/// A type as the formula checker sees it: the value types, plus the types of literals, which adapt to what they meet
/// as Swift's literals do, and `any` after an error, so one mistake isn't reported again by everything that uses it.
indirect enum CheckedType: Hashable, Sendable, CustomStringConvertible {
    case null
    case bool, integer, number, decimal, string, id, date, duration, money, image
    case integerLiteral
    case numberLiteral
    case stringLiteral(Set<String>)
    case enumeration(String)
    case record(String)
    case list(CheckedType)
    case optional(CheckedType)
    case any

    var description: String {
        switch self {
        case .null: "null"
        case .bool: "bool"
        case .integer: "integer"
        case .number: "number"
        case .decimal: "decimal"
        case .string: "string"
        case .id: "id"
        case .date: "date"
        case .duration: "duration"
        case .money: "money"
        case .image: "image"
        case .integerLiteral: "an integer literal"
        case .numberLiteral: "a number literal"
        case .stringLiteral(let values): values.count == 1 ? "the string '\(values.first ?? "")'" : "a string literal"
        case .enumeration(let name): name.hasPrefix("#") ? String(name.dropFirst()) : name
        case .record(let name): name.hasPrefix("#") ? "a record" : name
        case .list(let element): "list<\(element)>"
        case .optional(let wrapped): "\(wrapped)?"
        case .any: "any"
        }
    }

    var unwrapped: CheckedType {
        if case .optional(let wrapped) = self { return wrapped.unwrapped }
        return self
    }

    var isOptional: Bool {
        switch self {
        case .optional, .null: true
        default: false
        }
    }

    var isNumeric: Bool {
        switch self {
        case .integer, .number, .decimal, .integerLiteral, .numberLiteral: true
        default: false
        }
    }

    var isText: Bool {
        switch self {
        case .string, .id, .stringLiteral: true
        default: false
        }
    }
}

/// A formula's type, and whether its value holds personal data. Sensitivity is carried through every operator and
/// function, so it never depends on what a value looks like.
struct TypedValue: Hashable, Sendable {
    var type: CheckedType
    /// Whether the value holds personal data or was computed from some. For a list, that includes which elements it
    /// has: a list a sensitive value chose, by a filter's predicate or take's count, is sensitive as a whole, so its
    /// count, its emptiness and its first element are too.
    var isSensitive: Bool
    /// For a list, whether its elements' own values hold personal data, whatever chose them. It differs from
    /// `isSensitive` only for a list a sensitive value chose, and only a person's own choice among the elements a
    /// `ForEach` shows reads it (see `FormulaContext.chosenElements`).
    var elementsAreSensitive: Bool

    init(_ type: CheckedType, isSensitive: Bool = false) {
        self.type = type
        self.isSensitive = isSensitive
        self.elementsAreSensitive = isSensitive
    }

    /// A list a selection gives: sensitive as a whole when `isSensitive`, its elements only when
    /// `elementsAreSensitive`.
    init(_ type: CheckedType, isSensitive: Bool, elementsAreSensitive: Bool) {
        self.type = type
        self.isSensitive = isSensitive || elementsAreSensitive
        self.elementsAreSensitive = elementsAreSensitive
    }
}

/// The records and enumerations formulas may meet, by name: those data files and providers declare, the built-in
/// ones, and the anonymous records of scopes, whose names begin with `#`.
struct TypeTable: Sendable {
    struct Field: Hashable, Sendable {
        var type: CheckedType
        var isSensitive: Bool
    }

    var records: [String: [String: Field]] = [:]
    var enumerations: [String: Set<String>] = [
        "#phase": ["loading", "loaded", "empty", "failed"],
        "#errorKind": ["refused", "cancelled", "failed", "offline", "permissionDenied"],
        "#layoutDirection": ["leftToRight", "rightToLeft"],
        "#colorScheme": ["light", "dark"],
        "#sizeClass": ["compact", "regular"]
    ]

    /// The checker's type for a declared type. A name that's neither a record nor an enumeration is `any`; the
    /// validator reports it where it's declared.
    func checked(_ type: ValueType) -> CheckedType {
        switch type {
        case .bool: .bool
        case .integer: .integer
        case .number: .number
        case .decimal: .decimal
        case .string, .text: .string
        case .id: .id
        case .date: .date
        case .duration: .duration
        case .money: .money
        case .image: .image
        case .named(let name):
            if records[name] != nil {
                .record(name)
            } else if enumerations[name] != nil {
                .enumeration(name)
            } else {
                .any
            }
        case .list(let element): .list(checked(element))
        case .optional(let wrapped): .optional(checked(wrapped))
        }
    }

    /// The fields of a record type or of a built-in value with members.
    func fields(of type: CheckedType) -> [String: Field]? {
        switch type {
        case .record(let name): return records[name]
        case .money:
            return [
                "amount": Field(type: .decimal, isSensitive: false),
                "currency": Field(type: .string, isSensitive: false)
            ]
        case .image: return ["label": Field(type: .optional(.string), isSensitive: false)]
        default: return nil
        }
    }

    // MARK: Relations

    /// Whether a value of type `actual` may be used where `expected` is.
    func isAssignable(_ actual: CheckedType, to expected: CheckedType) -> Bool {
        if actual == expected || actual == .any || expected == .any { return true }
        switch (actual, expected) {
        case (.integerLiteral, .integer), (.integerLiteral, .number), (.integerLiteral, .decimal): return true
        case (.numberLiteral, .number), (.numberLiteral, .decimal): return true
        case (.stringLiteral, .string), (.stringLiteral, .id): return true
        case (.stringLiteral(let values), .enumeration(let name)): return values.isSubset(of: enumerations[name] ?? [])
        case (.null, .optional): return true
        case (.optional(let wrapped), .optional(let expectedWrapped)): return isAssignable(wrapped, to: expectedWrapped)
        case (_, .optional(let expectedWrapped)): return isAssignable(actual, to: expectedWrapped)
        case (.list(let element), .list(let expectedElement)): return isAssignable(element, to: expectedElement)
        default: return false
        }
    }

    /// The one type two values share, as both branches of a conditional or both sides of `==` must; nil when none.
    func unify(_ lhs: CheckedType, _ rhs: CheckedType) -> CheckedType? {
        if lhs == rhs { return lhs }
        switch (lhs, rhs) {
        case (.any, _): return rhs
        case (_, .any): return lhs
        case (.stringLiteral(let left), .stringLiteral(let right)): return .stringLiteral(left.union(right))
        case (.integerLiteral, .numberLiteral), (.numberLiteral, .integerLiteral): return .numberLiteral
        case (.null, .optional), (.optional, .null): return lhs == .null ? rhs : lhs
        case (.null, _): return .optional(rhs)
        case (_, .null): return .optional(lhs)
        case (.optional(let left), .optional(let right)): return unify(left, right).map(CheckedType.optional)
        case (.optional(let left), _): return unify(left, rhs).map(CheckedType.optional)
        case (_, .optional(let right)): return unify(lhs, right).map(CheckedType.optional)
        case (.list(let left), .list(let right)): return unify(left, right).map(CheckedType.list)
        default:
            if isAssignable(lhs, to: rhs) { return rhs }
            if isAssignable(rhs, to: lhs) { return lhs }
            return nil
        }
    }

    /// A literal's type made concrete, for a result that's stored: an integer literal becomes an integer.
    func concrete(_ type: CheckedType) -> CheckedType {
        switch type {
        case .integerLiteral: .integer
        case .numberLiteral: .decimal
        case .stringLiteral: .string
        case .list(let element): .list(concrete(element))
        case .optional(let wrapped): .optional(concrete(wrapped))
        default: type
        }
    }
}

/// How far a remote payload reaches a value: whether it can only bound the value, or set it.
enum RemoteReach: Int, Comparable, Sendable {
    /// No remote payload reaches the value.
    case none
    /// A remote value bounds what the value can be, without setting it: state a control binds under a remote limit,
    /// such as a quantity a person picks up to a remote maximum, and whatever is carried from it into state or a
    /// parameter.
    case bounded
    /// A remote value is the value, or chose it: a remote setting, or an element of a list one chose.
    case chosen

    static func < (lhs: RemoteReach, rhs: RemoteReach) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// What a formula may read where it's written: the type of each root, and the paths proven present there.
struct FormulaContext: Sendable {
    /// The roots by name.
    var roots: [String: TypedValue]
    /// Paths proven not null where the formula is, by an enclosing `if` or a data phase's `loaded` slot.
    var facts: Set<String> = []
    /// The paths a remote payload reaches, and how far: each remote setting, as `settings.<key>`; each name bound to
    /// a value read from one, such as a `ForEach`'s element; and the state and parameters a remote value bounds.
    var remotePaths: [String: RemoteReach] = [:]
    /// The names bound to an element of a list a sensitive value chose, such as a `ForEach`'s element over
    /// `filter(items, search(it.title, screen.query))`, whose own values aren't sensitive. A person's own action on
    /// the element, such as a tap on its row, is a choice among what the screen shows, so there the element is as
    /// sensitive as its own values; anywhere else, an `appear` or a fragment's parameter, it tells what chose it, and
    /// ``revealingChoices()`` makes it sensitive.
    var chosenElements: Set<String> = []

    /// How far a remote payload reaches `formula`: the furthest reach of any path it reads, since a formula that
    /// reads a remote value is remote as a whole, whatever else it reads.
    func remoteReach(of formula: Formula) -> RemoteReach {
        var reach = RemoteReach.none
        for path in formula.paths {
            for (remote, pathReach) in remotePaths where pathReach > reach
                && (path == remote || path.hasPrefix(remote + ".") || path.hasPrefix(remote + "[")) {
                reach = pathReach
            }
        }
        return reach
    }

    /// How far a remote payload reaches `argument`: a literal is never reached, a formula as far as it reads.
    func remoteReach(of argument: ArgumentValue) -> RemoteReach {
        if case .formula(let formula) = argument { remoteReach(of: formula) } else { .none }
    }

    /// The names of the `arguments` whose values a remote value only bounds, so the parameters they're given to are
    /// followed as bounded too.
    func boundedArguments(_ arguments: [Identifier: ArgumentValue]) -> Set<Identifier> {
        Set(arguments.compactMap { name, argument in remoteReach(of: argument) == .bounded ? name : nil })
    }

    /// Whether a remote payload reaches `formula` at all, so the formula can't decide what a person can reach.
    func readsRemote(_ formula: Formula) -> Bool {
        remoteReach(of: formula) != .none
    }

    func adding(_ facts: Set<String>) -> FormulaContext {
        var context = self
        context.facts.formUnion(facts)
        return context
    }

    /// The context with `name` bound to `value`, which a remote payload reaches as far as `reach`, and which a
    /// sensitive value chose when `isChosen`. A binding hides an outer one of its name, and the facts proven about
    /// the outer one no longer hold.
    func binding(
        _ name: String,
        to value: TypedValue,
        reach: RemoteReach = .none,
        isChosen: Bool = false
    ) -> FormulaContext {
        var context = self.forgetting(name)
        context.roots[name] = value
        context.remotePaths[name] = reach == .none ? nil : reach
        if isChosen { context.chosenElements.insert(name) }
        return context
    }

    /// The context without the facts proven about `name` or any path under it, for a name bound again, such as a
    /// nested `ForEach`'s `item` or a nested predicate's `it`.
    func forgetting(_ name: String) -> FormulaContext {
        var context = self
        context.facts = facts.filter { !Self.isPath($0, under: name) }
        context.chosenElements.remove(name)
        return context
    }

    /// Whether `formula` reads an element a sensitive value chose, or a path under one, such as a nested `ForEach`'s
    /// list of the chosen element's parts: what it computes is chosen too.
    func readsChosenElement(_ formula: Formula) -> Bool {
        formula.paths.contains { path in chosenElements.contains { Self.isPath(path, under: $0) } }
    }

    /// The context where every element a sensitive value chose is sensitive: for what isn't a person's own choice
    /// among the elements shown, such as an action an `appear` runs or a fragment's parameter.
    func revealingChoices() -> FormulaContext {
        var context = self
        for name in chosenElements {
            context.roots[name]?.isSensitive = true
            context.roots[name]?.elementsAreSensitive = true
        }
        context.chosenElements = []
        return context
    }

    /// Whether `path` is `name` or a path under it.
    static func isPath(_ path: String, under name: String) -> Bool {
        path == name || path.hasPrefix(name + ".") || path.hasPrefix(name + "[")
    }
}
