import NamusKitLanguage

/// The capabilities an app's Swift allows its definitions to use: the set the binary agreed to.
///
/// A definition can only ask for what this policy allows, so a bundle can never reach for more than the app's
/// reviewed code accepted. It fails closed: a policy allows nothing until the app names what it allows, the
/// renderer's own effects (`link.open`, `api.send`, `share.show`, `permission.request`) included.
///
/// ```swift
/// let policy = CapabilityPolicy(allowing: ["link.open", "message.send"])
/// ```
///
/// An app's tests should check that the policy and the manifest's `capabilities` list name the same capabilities.
public struct CapabilityPolicy: Hashable, Sendable {
    /// A policy that allows nothing: the default, until an app names what it allows.
    public static let allowingNothing = CapabilityPolicy(allowing: [])

    /// The capabilities allowed, by name.
    public let allowed: Set<QualifiedName>

    /// A policy that allows the capabilities named in `allowed`, and nothing else.
    public init(allowing allowed: Set<QualifiedName>) {
        self.allowed = allowed
    }

    /// Whether the capability named `name` is allowed.
    public func allows(_ name: QualifiedName) -> Bool {
        allowed.contains(name)
    }
}
