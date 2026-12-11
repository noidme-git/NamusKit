import NamusKitCore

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
