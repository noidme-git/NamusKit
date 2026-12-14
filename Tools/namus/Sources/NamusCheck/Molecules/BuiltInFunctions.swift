/// The built-in functions of 8.5.6, the closed list of 0.1 §4 with `count` of one argument and `verbatim`: each
/// name with the numbers of arguments it takes. What each takes and gives is typed where it is called.
enum BuiltInFunctions {
    /// The numbers of arguments each function takes.
    static let arities: [String: ClosedRange<Int>] = [
        "count": 1...1, "isEmpty": 1...1, "contains": 2...2, "first": 1...1, "last": 1...1, "take": 2...2,
        "filter": 2...2, "any": 2...2, "all": 2...2, "sum": 2...3, "min": 2...2, "max": 2...2, "abs": 1...1,
        "round": 1...1, "floor": 1...1, "ceil": 1...1, "clamp": 3...3, "length": 1...1, "isBlank": 1...1,
        "search": 2...2, "startsWith": 2...2, "money": 2...2, "ratio": 2...2, "date": 1...1, "isBefore": 2...2,
        "verbatim": 1...1
    ]

    /// The functions that take a lambda as their second argument.
    static let takingALambda: Set<String> = ["filter", "any", "all", "sum"]
}
