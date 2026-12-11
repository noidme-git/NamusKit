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

    /// What the modules declare: their identifiers, and the capabilities they provide, by name, with their
    /// providers in the app's order.
    private struct Declarations {
        var ids = Set<ModuleID>()
        var capabilities: [String: AnyCapability] = [:]
        var providers: [String: [ModuleID]] = [:]
    }

    /// Each module's dependencies, resolved to the modules that satisfy them, after checking the modules' identifiers
    /// and capabilities.
    private static func requirements(
        of modules: [any Module],
        log: Log
    ) throws(AppError) -> [ModuleID: [Requirement]] {
        let declarations = try declarations(of: modules)
        var requirements: [ModuleID: [Requirement]] = [:]
        for module in modules {
            var list: [Requirement] = []
            for dependency in module.dependencies {
                if let requirement = try requirement(for: dependency, of: module.id, in: declarations, log: log) {
                    list.append(requirement)
                }
            }
            requirements[module.id] = list
        }
        return requirements
    }

    /// One dependency of `module`, resolved; nil for an optional dependency on a module the app doesn't have.
    private static func requirement(
        for dependency: Dependency,
        of module: ModuleID,
        in declarations: Declarations,
        log: Log
    ) throws(AppError) -> Requirement? {
        switch dependency.target {
        case .module(let id) where id == module:
            throw .dependencyCycle([id, id])
        case .module(let id):
            if declarations.ids.contains(id) {
                return Requirement(dependency: dependency, providers: [id])
            }
            guard dependency.isOptional else { throw .missingModule(id, requiredBy: module) }
            log.debug("\(public: module) has no \(public: id), an optional dependency")
            return nil
        case .capability(let capability):
            if let existing = declarations.capabilities[capability.name], existing != capability {
                throw .conflictingCapability(capability.name)
            }
            let found = declarations.providers[capability.name, default: []]
            if found.isEmpty {
                guard dependency.isOptional else {
                    throw .missingProvider(capability: capability.name, requiredBy: module)
                }
                log.debug("\(public: module) has no provider of \(public: capability.name), an optional dependency")
            }
            return Requirement(dependency: dependency, providers: found.filter { $0 != module })
        }
    }

    /// The modules' identifiers and capabilities, checked: no identifier twice, no capability name with two types or
    /// provider counts, and no second provider of a capability that allows one.
    private static func declarations(of modules: [any Module]) throws(AppError) -> Declarations {
        var declarations = Declarations()
        for module in modules where !declarations.ids.insert(module.id).inserted {
            throw .duplicateModule(module.id)
        }
        for module in modules {
            for capability in module.capabilities {
                if let existing = declarations.capabilities[capability.name], existing != capability {
                    throw .conflictingCapability(capability.name)
                }
                declarations.capabilities[capability.name] = capability
                var found = declarations.providers[capability.name, default: []]
                if !found.contains(module.id) {
                    found.append(module.id)
                }
                declarations.providers[capability.name] = found
                if !capability.allowsManyProviders, found.count > 1 {
                    throw .duplicateProvider(capability: capability.name, modules: found)
                }
            }
        }
        return declarations
    }

    /// The start-up order: each step takes the first module, in the app's order, whose dependencies have all been
    /// taken.
    private static func order(
        of ids: [ModuleID],
        requirements: [ModuleID: [Requirement]]
    ) throws(AppError) -> [ModuleID] {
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
