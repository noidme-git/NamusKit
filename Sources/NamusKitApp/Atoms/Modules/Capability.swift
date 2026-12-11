/// Something a module offers the others, named and typed: a payment service, a search index, a list of settings
/// sections.
///
/// A capability is a key. The module that provides it declares it in ``Module/capabilities`` and hands over its
/// value while it starts, with ``ModuleContext/provide(_:for:)``; the modules that need it declare a
/// ``ModuleDependency/capability(_:)`` and read the value with ``ModuleContext/value(for:)``. Declare each capability
/// once, as a static constant, so every module uses the same name and type:
///
/// ```swift
/// extension Capability where Value == any PaymentService {
///     static let payments = Capability("payments")
/// }
///
/// extension Capability where Value == SettingsSection {
///     static let settingsSections = Capability("settings-sections", allowsManyProviders: true)
/// }
/// ```
///
/// A capability has one provider unless it's declared with `allowsManyProviders`, as a list every module adds to is.
/// Its name, like a module's, is a constant written in code: the logs and errors write it as it is.
public struct Capability<Value: Sendable>: Sendable, Hashable, CustomStringConvertible {
    /// The capability's name, unique among the app's capabilities.
    public let name: String
    /// Whether several modules may provide it, each adding a value; otherwise exactly one may.
    public let allowsManyProviders: Bool

    /// Creates a capability.
    ///
    /// - Parameters:
    ///   - name: Its name, unique among the app's capabilities, written in code.
    ///   - allowsManyProviders: Whether several modules may provide it. One by default.
    public init(_ name: String, allowsManyProviders: Bool = false) {
        self.name = name
        self.allowsManyProviders = allowsManyProviders
    }

    /// The capability's name.
    public var description: String {
        name
    }
}

/// A capability of any value type, as a module lists the ones it provides in ``Module/capabilities``.
///
/// Two type-erased capabilities are equal when their names, their value types and whether they allow many providers
/// all match: a capability declared with another type under the same name is a mistake the dependency graph reports.
public struct AnyCapability: Sendable, Hashable, CustomStringConvertible {
    /// The capability's name.
    public let name: String
    /// Whether several modules may provide it.
    public let allowsManyProviders: Bool
    /// The value's type, which makes two declarations of one name with different types unequal.
    let valueType: ObjectIdentifier

    /// Erases the value type of `capability`.
    public init<Value>(_ capability: Capability<Value>) {
        name = capability.name
        allowsManyProviders = capability.allowsManyProviders
        valueType = ObjectIdentifier(Value.self)
    }

    /// The capability's name.
    public var description: String {
        name
    }
}
