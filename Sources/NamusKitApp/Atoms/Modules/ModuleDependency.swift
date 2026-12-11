/// Something a module needs before it can start: another module, or a capability whoever provides it.
///
/// ```swift
/// var dependencies: [ModuleDependency] {
///     [.module(.catalog), .capability(.payments), .capability(.analytics).optional]
/// }
/// ```
///
/// A module starts after everything it depends on. A required dependency that's missing from the app is a mistake in
/// the app's set of modules, reported before anything starts; one that fails to start leaves the module unavailable.
/// An optional one only orders the start-up: the module starts after it when it's there, and without it when it's
/// missing or fails.
public struct ModuleDependency: Sendable, Hashable {
    /// What a dependency names.
    public enum Target: Sendable, Hashable {
        /// A module, by its identifier.
        case module(ModuleID)
        /// A capability, whichever module provides it.
        case capability(AnyCapability)
    }

    /// What the module depends on.
    public let target: Target
    /// Whether the module can start without it.
    public let isOptional: Bool

    /// Creates a dependency.
    public init(_ target: Target, isOptional: Bool = false) {
        self.target = target
        self.isOptional = isOptional
    }

    /// A required dependency on the module `id`.
    public static func module(_ id: ModuleID) -> ModuleDependency {
        ModuleDependency(.module(id))
    }

    /// A required dependency on `capability`. For a capability with many providers, the module starts after all of
    /// them, and needs at least one of them to have started.
    public static func capability<Value>(_ capability: Capability<Value>) -> ModuleDependency {
        ModuleDependency(.capability(AnyCapability(capability)))
    }

    /// The same dependency, made optional: the module starts after it when it's there, and without it otherwise.
    public var optional: ModuleDependency {
        ModuleDependency(target, isOptional: true)
    }
}
