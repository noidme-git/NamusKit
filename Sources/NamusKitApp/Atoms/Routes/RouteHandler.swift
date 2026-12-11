/// A route and what opens it: what a module lists in ``Module/routes``, or the app passes to its ``AppModel``, for
/// each place a link can lead.
///
/// ```swift
/// var routes: [RouteHandler] {
///     [RouteHandler("order", path: "orders/{number}", parameters: ["number": .integer(in: 1...)]) { route in
///         await navigator.showOrder(route.integer("number"))
///     }]
/// }
/// ```
///
/// A module's route opens only while that module runs: a link to it while the module is failed or stopped is
/// refused. A route the app passes opens whenever the app runs.
public struct RouteHandler: Sendable {
    /// The links the route matches.
    public let pattern: RoutePattern
    /// Opens a matched route, on the main actor.
    let open: @MainActor @Sendable (Route) async -> Void

    /// Creates a handler for `pattern`.
    public init(_ pattern: RoutePattern, open: @escaping @MainActor @Sendable (Route) async -> Void) {
        self.pattern = pattern
        self.open = open
    }

    /// Creates a handler for a pattern made from its parts. See ``RoutePattern/init(_:path:parameters:scene:)``.
    public init(
        _ name: String,
        path: String,
        parameters: [String: RouteParameter] = [:],
        scene: SceneRole = .main,
        open: @escaping @MainActor @Sendable (Route) async -> Void
    ) {
        self.init(RoutePattern(name, path: path, parameters: parameters, scene: scene), open: open)
    }
}
