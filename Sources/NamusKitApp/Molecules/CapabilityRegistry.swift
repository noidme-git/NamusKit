import NamusKitCore
import Synchronization

/// The capabilities started modules have provided, by name, in the order they were provided, and which modules may
/// provide now.
///
/// A module may provide from the moment its start begins until it fails or stops; then its values are withdrawn, and
/// anything it provides later, as a start that ran over its time limit might, is refused.
///
/// It writes to the log under "app.capabilities": at debug each value provided and withdrawn, at warning each value
/// refused.
final class CapabilityRegistry: Sendable {
    private struct Provision {
        let module: ModuleID
        var value: any Sendable
    }

    private struct State {
        var provisions: [String: [Provision]] = [:]
        var open: Set<ModuleID> = []
    }

    private let state = Mutex(State())
    /// The log, under "app.capabilities".
    let log: Log

    /// Creates an empty registry.
    init(log: Log) {
        var log = log
        log.category = "app.capabilities"
        self.log = log
    }

    /// Lets `module` provide, as its start begins.
    func open(for module: ModuleID) {
        state.withLock { _ = $0.open.insert(module) }
    }

    /// Withdraws what `module` provided, and refuses what it provides from now on, as it fails or stops.
    func close(for module: ModuleID) {
        let withdrawn = state.withLock { state in
            state.open.remove(module)
            var count = 0
            for name in state.provisions.keys {
                let before = state.provisions[name]?.count ?? 0
                state.provisions[name]?.removeAll { $0.module == module }
                count += before - (state.provisions[name]?.count ?? 0)
            }
            return count
        }
        if withdrawn > 0 {
            log.debug("withdrew \(withdrawn) capabilities of \(public: module)")
        }
    }

    /// Keeps `module`'s value for `capability`, replacing one it provided before.
    ///
    /// - Throws: ``AppError/capabilityUnavailable(_:)`` when the module isn't starting or started.
    func provide<Value>(_ value: Value, for capability: Capability<Value>, by module: ModuleID) throws(AppError) {
        let isAccepted = state.withLock { state in
            guard state.open.contains(module) else { return false }
            var list = state.provisions[capability.name, default: []]
            if let index = list.firstIndex(where: { $0.module == module }) {
                list[index].value = value
            } else {
                list.append(Provision(module: module, value: value))
            }
            state.provisions[capability.name] = list
            return true
        }
        guard isAccepted else {
            log.warning("refused \(public: capability.name) from \(public: module), which isn't starting or started")
            throw .capabilityUnavailable(capability.name)
        }
        log.debug("\(public: module) provided \(public: capability.name)")
    }

    /// The values provided for `capability`, in the order they were provided.
    func values<Value>(for capability: Capability<Value>) -> [Value] {
        state.withLock { state in
            state.provisions[capability.name, default: []].compactMap { $0.value as? Value }
        }
    }

    /// Whether `module` has provided a value for the capability named `name`.
    func hasProvision(of name: String, by module: ModuleID) -> Bool {
        state.withLock { state in
            state.provisions[name, default: []].contains { $0.module == module }
        }
    }
}

/// What one module is given while it starts: reads and provides only what it declared, through the app's capability
/// registry.
struct StartContext: ModuleContext {
    let module: ModuleID
    let log: Log
    let stopwatch: Stopwatch
    let registry: Registry
    let sceneActivity: SceneActivity
    /// The capabilities the module declared a dependency on.
    let dependencies: Set<AnyCapability>
    /// The capabilities the module declared it provides.
    let provisions: Set<AnyCapability>
    let capabilities: CapabilityRegistry

    func value<Value>(for capability: Capability<Value>) throws(AppError) -> Value {
        guard let value = try values(for: capability).first else {
            capabilities.log.warning("\(public: module) found no started provider of \(public: capability.name)")
            throw .capabilityUnavailable(capability.name)
        }
        return value
    }

    func values<Value>(for capability: Capability<Value>) throws(AppError) -> [Value] {
        let key = AnyCapability(capability)
        guard dependencies.contains(key) || provisions.contains(key) else {
            capabilities.log.warning("\(public: module) read \(public: capability.name) without declaring it")
            throw .undeclaredDependency(capability: capability.name, module: module)
        }
        let values = capabilities.values(for: capability)
        capabilities.log.debug("\(public: module) read \(public: capability.name) from \(values.count) providers")
        return values
    }

    func provide<Value>(_ value: Value, for capability: Capability<Value>) throws(AppError) {
        guard provisions.contains(AnyCapability(capability)) else {
            capabilities.log.warning("\(public: module) provided \(public: capability.name) without declaring it")
            throw .undeclaredCapability(capability: capability.name, module: module)
        }
        try capabilities.provide(value, for: capability, by: module)
    }
}
