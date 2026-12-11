/// The values a formula may read, by root name. It fails closed: a formula reads only the roots bound here, a root
/// that isn't bound has no value, and there's no global object, no `this`, and nothing to fall back on.
///
/// The roots are a closed list, ``Root``: the scopes every screen has, the result or error of a finished action, and
/// the names a `ForEach` brings. A scope can't be made from an arbitrary dictionary, so no name a document holds can
/// become a root.
///
/// ```swift
/// let scope = EvaluationScope()
///     .binding(.screen, to: .record(["quantity": .integer(2)]))
///     .binding(.settings, to: .record(["maximumQuantity": .integer(10)]))
/// let value = try evaluator.evaluate(formula, in: scope)
/// ```
public struct EvaluationScope: Sendable {
    /// A name a formula may start a path with.
    public struct Root: Hashable, Sendable, CustomStringConvertible {
        /// The root's name.
        public let name: String

        private init(_ name: String) {
            self.name = name
        }

        /// The app's state.
        public static let app = Root("app")
        /// The screen's state.
        public static let screen = Root("screen")
        /// The screen's or fragment's parameters, written `params` in formulas.
        public static let parameters = Root("params")
        /// The screen's data sources: each a record of `phase`, `value`, `error`, `isRefreshing` and `hasMore`.
        public static let data = Root("data")
        /// The settings.
        public static let settings = Root("settings")
        /// Read-only context, written `env` in formulas: locale, layout direction, text size, whether the device is
        /// online, the time.
        public static let environment = Root("env")
        /// A finished action's result, inside `then`.
        public static let result = Root("result")
        /// A failed action's error, inside `catch`: a record with `kind`.
        public static let error = Root("error")
        /// The index of the current element inside a `ForEach`.
        public static let index = Root("index")

        /// The current element inside a `ForEach`, under the name its `as` gives (`item` by default). A reserved
        /// name, such as `app`, gives a root no formula can read, so an element can never stand in for a scope.
        public static func element(_ name: Identifier) -> Root {
            reserved.contains(name.rawValue) ? Root("#" + name.rawValue) : Root(name.rawValue)
        }

        /// The fixed roots, which no `ForEach` may take as its element's name.
        static let reserved: Set<String> = [
            "app", "screen", "params", "data", "settings", "env", "result", "error", "index", "it", "true", "false",
            "null"
        ]

        /// The root's name.
        public var description: String { name }
    }

    private var roots: [String: Value] = [:]

    /// A scope with no roots bound: every path has no value.
    public init() {}

    /// The scope with `root` bound to `value`, replacing any value it had.
    public func binding(_ root: Root, to value: Value) -> EvaluationScope {
        var scope = self
        scope.roots[root.name] = value
        return scope
    }

    /// The value bound to the root named `name`, or nil.
    func value(ofRoot name: String) -> Value? {
        roots[name]
    }
}
