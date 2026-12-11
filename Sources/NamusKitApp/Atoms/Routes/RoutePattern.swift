/// The links a route matches: a path with named parameters, the rules each parameter follows, and the scene it
/// belongs in.
///
/// The path is written without a scheme or host, with each parameter in braces, such as `"orders/{number}"`; an empty
/// path matches the app's root. Every parameter in the path, and every query parameter the route reads, is described
/// in `parameters`; a query item the route doesn't describe is ignored and never reaches the handler.
///
/// ```swift
/// RoutePattern("search", path: "search", parameters: [
///     "q": .text(maximumLength: 100),
///     "page": .integer(in: 1...500).optional,
/// ])
/// ```
///
/// Literal segments are ASCII and match whatever their letters' case; parameters keep the case the link gave. Where
/// two routes could match one link, the one with a literal segment earlier wins: `"products/new"` before
/// `"products/{id}"`.
public struct RoutePattern: Sendable, Hashable {
    /// The route's name, unique among the app's routes, written in code. Logs write it as it is.
    public let name: String
    /// The path, with parameters in braces, such as `"orders/{number}"`.
    public let path: String
    /// The rules of the path's parameters and the query parameters the route reads, by name.
    public let parameters: [String: RouteParameter]
    /// The role of the scene the route belongs in.
    public let scene: SceneRole

    /// Creates a pattern. A route table checks it when it's added, and refuses one it can't use.
    ///
    /// - Parameters:
    ///   - name: The route's name, written in code.
    ///   - path: The path, such as `"orders/{number}"`.
    ///   - parameters: The rules of every parameter in the path, and of the query parameters the route reads.
    ///   - scene: The role of the scene the route belongs in. The main window by default.
    public init(
        _ name: String,
        path: String,
        parameters: [String: RouteParameter] = [:],
        scene: SceneRole = .main
    ) {
        self.name = name
        self.path = path
        self.parameters = parameters
        self.scene = scene
    }
}
