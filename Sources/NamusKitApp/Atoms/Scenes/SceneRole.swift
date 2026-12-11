/// What a scene is for: the main window, or one an app opens for one thing, such as composing or a call.
///
/// A route names the role of the scene it belongs in, so its handler can bring that scene forward, and each scene
/// says its role when it reports its activity. The name is a constant written in code, and the logs write it as it
/// is.
///
/// ```swift
/// extension SceneRole {
///     static let checkout = SceneRole("checkout")
/// }
/// ```
public struct SceneRole: Hashable, Sendable, CustomStringConvertible {
    /// The role's name, as written in code.
    public let name: String

    /// Creates a role from a name written in code.
    public init(_ name: String) {
        self.name = name
    }

    /// The app's main window: where routes go unless they name another role.
    public static let main = SceneRole("main")

    /// The role's name.
    public var description: String {
        name
    }
}
