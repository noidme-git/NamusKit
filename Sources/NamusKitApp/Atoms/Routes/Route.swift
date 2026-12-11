import Foundation

/// A place in the app a link leads to, once the link has been checked: the route's name, its typed parameters, the
/// scene it belongs in, and where the link came from.
///
/// A route is what the app passes around instead of a URL or its text: its parameters are already checked against
/// the route's rules, and typed. Only a ``RouteTable`` makes one, from a link or a path it has checked, so a handler
/// never gets a route that skipped the checks; the app opens its own places with ``AppModel/open(path:query:from:)``.
///
/// ```swift
/// RouteHandler("product", path: "products/{id}", parameters: ["id": .integer(in: 1...)]) { route in
///     guard let id = route.integer("id") else { return }
///     navigator.showProduct(id)
/// }
/// ```
public struct Route: Sendable, Hashable {
    /// The name of the route that matched, as its ``RoutePattern`` gives it.
    public let name: String
    /// The parameters, by name: the path's, and the query's that the link gave.
    public let parameters: [String: RouteValue]
    /// The role of the scene the route belongs in.
    public let scene: SceneRole
    /// Where the link came from.
    public let source: LinkSource

    /// Creates a route from values a route table has checked against the route's pattern.
    init(
        name: String,
        parameters: [String: RouteValue] = [:],
        scene: SceneRole = .main,
        source: LinkSource = .app
    ) {
        self.name = name
        self.parameters = parameters
        self.scene = scene
        self.source = source
    }

    /// The integer parameter `name`, or nil when there's none or it isn't an integer.
    public func integer(_ name: String) -> Int? {
        if case .integer(let value)? = parameters[name] { value } else { nil }
    }

    /// The text parameter `name`, a token's, a choice's or free text, or nil when there's none or it isn't text.
    public func text(_ name: String) -> String? {
        if case .text(let value)? = parameters[name] { value } else { nil }
    }

    /// The UUID parameter `name`, or nil when there's none or it isn't a UUID.
    public func uuid(_ name: String) -> UUID? {
        if case .uuid(let value)? = parameters[name] { value } else { nil }
    }

    /// The Boolean parameter `name`, or nil when there's none or it isn't a Boolean.
    public func boolean(_ name: String) -> Bool? {
        if case .boolean(let value)? = parameters[name] { value } else { nil }
    }
}

/// A route parameter's value, typed by its ``RouteParameter`` rules.
public enum RouteValue: Sendable, Hashable {
    /// A whole number.
    case integer(Int)
    /// Text: a token, a choice or free text.
    case text(String)
    /// A UUID.
    case uuid(UUID)
    /// A Boolean.
    case boolean(Bool)
}

/// Where a link came from: the system opening a URL, a notification someone opened, a shortcut, or the app itself.
public enum LinkSource: String, Sendable, CaseIterable, CustomStringConvertible {
    /// A URL the system opened in the app: a custom scheme, a universal link, a QR code.
    case url
    /// A notification someone opened.
    case notification
    /// A Home Screen quick action, a widget or a Siri shortcut.
    case shortcut
    /// The app itself, navigating the way a link would.
    case app

    /// The case's name.
    public var description: String {
        rawValue
    }
}
