import NamusKitCore

/// What a module is given while it starts: the capabilities it depends on, a place to provide its own, and the app's
/// log, clock and registrations.
///
/// A module reads only the capabilities it declared a dependency on, and provides only the ones it declared, each
/// under the value type it declared: anything else throws, so the start-up order the app worked out from the
/// declarations is the order the modules really need.
///
/// ```swift
/// func start(with context: any ModuleContext) async throws {
///     var log = context.log
///     log.category = "catalog"
///     let store = try await CatalogStore.open(log: log)
///     try context.provide(store, for: .catalog)
/// }
/// ```
public protocol ModuleContext: Sendable {
    /// The module being started.
    var module: ModuleID { get }

    /// The app's log. Write on a copy under the module's own category.
    var log: Log { get }

    /// The app's clock, as a stopwatch that started when the app model was made.
    var stopwatch: Stopwatch { get }

    /// Everything the app's modules registered, for the entries of a type the module reads, such as settings
    /// sections.
    var registry: Registry { get }

    /// The app's activity as the module starts. Later changes come through ``Module/sceneActivityChanged(to:)``.
    var sceneActivity: SceneActivity { get }

    /// The value of a capability the module depends on. For a capability with many providers, the value of the one
    /// that started first; read them all with ``values(for:)``.
    ///
    /// - Throws: ``AppError/undeclaredDependency(capability:module:)`` when the module didn't declare a dependency on
    ///   `capability`, or ``AppError/capabilityUnavailable(_:)`` when no provider of it has started, as when an
    ///   optional dependency is missing.
    func value<Value>(for capability: Capability<Value>) throws(AppError) -> Value

    /// The values of a capability the module depends on, from every provider that has started, in the order they
    /// started; empty when none has.
    ///
    /// - Throws: ``AppError/undeclaredDependency(capability:module:)`` when the module didn't declare a dependency on
    ///   `capability`.
    func values<Value>(for capability: Capability<Value>) throws(AppError) -> [Value]

    /// Hands over the module's value for a capability it declared. Providing it again replaces the value.
    ///
    /// - Throws: ``AppError/undeclaredCapability(capability:module:)`` when the module didn't declare `capability`,
    ///   or ``AppError/capabilityUnavailable(_:)`` when the module's start has already ended, failed or timed out.
    func provide<Value>(_ value: Value, for capability: Capability<Value>) throws(AppError)
}
