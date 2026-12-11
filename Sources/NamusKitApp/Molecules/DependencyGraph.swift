import NamusKitCore

/// The order an app's modules start in, worked out from what each one depends on, or the mistake that makes an order
/// impossible.
///
/// A module comes after every module it depends on, and after every provider of each capability it depends on. Among
/// modules that could come next, the one listed first in the app's modules does, so the same modules always start in
/// the same order.
///
/// ```swift
/// let graph = try DependencyGraph([catalog, payments, checkout])
/// graph.order // ["catalog", "payments", "checkout"]
/// ```
///
/// The graph writes to the log under "app.graph": at debug the order it worked out and the optional dependencies it
/// found missing, and at error the mistake that stopped it.
public struct DependencyGraph: Sendable {
    /// One dependency of a module, with the modules that satisfy it: the module it names, or the providers of the
    /// capability it names, in the app's order, leaving out the module itself.
    struct Requirement: Sendable {
        let dependency: Dependency
        let providers: [ModuleID]
    }

    /// The modules, in the order they start.
    public let order: [ModuleID]
    /// Each module's dependencies, resolved to the modules that satisfy them.
    let requirements: [ModuleID: [Requirement]]

    /// Works out the start-up order of `modules`.
    ///
    /// - Parameters:
    ///   - modules: The app's modules, in the order the app lists them.
    ///   - log: Where the graph writes what it found.
    /// - Throws: ``AppError/duplicateModule(_:)``, ``AppError/missingModule(_:requiredBy:)``,
    ///   ``AppError/missingProvider(capability:requiredBy:)``, ``AppError/duplicateProvider(capability:modules:)``,
    ///   ``AppError/conflictingCapability(_:)`` or ``AppError/dependencyCycle(_:)``, naming the modules involved.
    public init(_ modules: [any Module], log: Log = .disabled) throws(AppError) {
        var log = log
        log.category = "app.graph"
        do throws(AppError) {
            let requirements = try Self.requirements(of: modules, log: log)
            order = try Self.order(of: modules.map(\.id), requirements: requirements)
            self.requirements = requirements
        } catch {
            log.error("couldn't order \(modules.count) modules: \(error)")
            throw error
        }
        let edges = requirements.values.reduce(0) { $0 + $1.reduce(0) { $0 + $1.providers.count } }
        log.debug("ordered \(order.count) modules over \(edges) dependencies")
    }

    /// The modules that depend on `module`, directly or through others, in start-up order.
    public func dependents(of module: ModuleID) -> [ModuleID] {
        var found: Set<ModuleID> = [module]
        // In start-up order, every dependent comes after what it depends on, so one pass finds them all.
        for id in order where !found.contains(id) {
            let needsFound = requirements[id, default: []].contains { requirement in
                requirement.providers.contains(where: found.contains)
            }
            if needsFound {
                found.insert(id)
            }
        }
        return order.filter { $0 != module && found.contains($0) }
    }

    // MARK: Working it out

    /// Each module's dependencies, resolved to the modules that satisfy them, after checking the modules' identifiers
    /// and capabilities.
    private static func requirements(of modules: [any Module], log: Log) throws(AppError) -> [ModuleID: [Requirement]] {
        var ids = Set<ModuleID>()
        for module in modules where !ids.insert(module.id).inserted {
            throw .duplicateModule(module.id)
        }
        let (declared, providers) = try capabilities(of: modules)
        var requirements: [ModuleID: [Requirement]] = [:]
        for module in modules {
            var list: [Requirement] = []
            for dependency in module.dependencies {
                switch dependency.target {
                case .module(let id) where id == module.id:
                    throw .dependencyCycle([id, id])
                case .module(let id):
                    if ids.contains(id) {
                        list.append(Requirement(dependency: dependency, providers: [id]))
                    } else if dependency.isOptional {
                        log.debug("\(public: module.id) has no \(public: id), an optional dependency")
                    } else {
                        throw .missingModule(id, requiredBy: module.id)
                    }
                case .capability(let capability):
                    if let existing = declared[capability.name], existing != capability {
                        throw .conflictingCapability(capability.name)
                    }
                    let found = providers[capability.name, default: []]
                    if found.isEmpty, !dependency.isOptional {
                        throw .missingProvider(capability: capability.name, requiredBy: module.id)
                    }
                    if found.isEmpty {
                        log.debug("\(public: module.id) has no provider of \(public: capability.name), an optional dependency")
                    }
                    list.append(Requirement(dependency: dependency, providers: found.filter { $0 != module.id }))
                }
            }
            requirements[module.id] = list
        }
        return requirements
    }

    /// The capabilities the modules declare, by name, and their providers in the app's order.
    private static func capabilities(
        of modules: [any Module]
    ) throws(AppError) -> (declared: [String: AnyCapability], providers: [String: [ModuleID]]) {
        var declared: [String: AnyCapability] = [:]
        var providers: [String: [ModuleID]] = [:]
        for module in modules {
            for capability in module.capabilities {
                if let existing = declared[capability.name], existing != capability {
                    throw .conflictingCapability(capability.name)
                }
                declared[capability.name] = capability
                if !providers[capability.name, default: []].contains(module.id) {
                    providers[capability.name, default: []].append(module.id)
                }
                let found = providers[capability.name, default: []]
                if !capability.allowsManyProviders, found.count > 1 {
                    throw .duplicateProvider(capability: capability.name, modules: found)
                }
            }
        }
        return (declared, providers)
    }

    /// The start-up order: each step takes the first module, in the app's order, whose dependencies have all been
    /// taken.
    private static func order(of ids: [ModuleID], requirements: [ModuleID: [Requirement]]) throws(AppError) -> [ModuleID] {
        var remaining = ids
        var taken = Set<ModuleID>()
        var order: [ModuleID] = []
        while !remaining.isEmpty {
            let next = remaining.firstIndex { id in
                requirements[id, default: []].allSatisfy { $0.providers.allSatisfy(taken.contains) }
            }
            guard let next else {
                throw .dependencyCycle(cycle(among: remaining, requirements: requirements))
            }
            let id = remaining.remove(at: next)
            taken.insert(id)
            order.append(id)
        }
        return order
    }

    /// One circle among the modules left over, from the first of them back to itself, such as `[a, b, a]`.
    ///
    /// Each module left over waits for another one left over, so following the first of those from module to module
    /// comes back to a module already passed.
    private static func cycle(among remaining: [ModuleID], requirements: [ModuleID: [Requirement]]) -> [ModuleID] {
        let left = Set(remaining)
        guard let first = remaining.first else { return [] }
        var path = [first]
        var positions = [first: 0]
        while let current = path.last {
            let next = requirements[current, default: []].lazy.flatMap(\.providers).first(where: left.contains)
            guard let next else { return path }
            if let start = positions[next] {
                return Array(path[start...]) + [next]
            }
            positions[next] = path.count
            path.append(next)
        }
        return path
    }
}
