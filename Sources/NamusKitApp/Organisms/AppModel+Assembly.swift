import NamusKitCore

extension AppModel {
    /// The app's modules and routes put together, before anything starts: the start-up order, the modules'
    /// registrations, the route table and each route's handler and module, or the mistake that stopped it.
    struct Assembly {
        private(set) var graph: DependencyGraph?
        private(set) var registry = Registry()
        private(set) var table: RouteTable
        private(set) var handlers: [String: RouteHandler] = [:]
        /// The module that registered each route; a route the app gave has none.
        private(set) var owners: [String: ModuleID] = [:]
        private(set) var problem: AppError?

        /// Orders the modules, collects their registrations in start-up order, and reads every route.
        init(modules: [any Module], routes: [RouteHandler], origins: LinkOrigins, required: Set<ModuleID>, log: Log) {
            table = RouteTable(origins: origins, log: log)
            do throws(AppError) {
                let graph = try DependencyGraph(modules, log: log)
                let ids = Set(graph.order)
                let unknown = required.sorted { $0.rawValue < $1.rawValue }.first { !ids.contains($0) }
                if let unknown {
                    throw AppError.missingModule(unknown, requiredBy: nil)
                }
                try collect(modules, in: graph.order, routes: routes)
                self.graph = graph
            } catch {
                problem = error
                handlers = [:]
                owners = [:]
            }
        }

        /// Asks each module for its registrations, in `order`, then adds each module's routes, and the app's, to
        /// the table, each with the module it belongs to.
        ///
        /// - Throws: ``AppError/invalidRoute(_:)`` for a pattern the table can't use, and
        ///   ``AppError/duplicateRoute(_:)`` for a route with another's name or links, whoever added them.
        private mutating func collect(
            _ modules: [any Module],
            in order: [ModuleID],
            routes: [RouteHandler]
        ) throws(AppError) {
            let byID = Dictionary(modules.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for id in order {
                byID[id]?.register(into: &registry)
            }
            for id in order {
                for handler in byID[id]?.routes ?? [] {
                    try add(handler, ownedBy: id)
                }
            }
            for handler in routes {
                try add(handler, ownedBy: nil)
            }
        }

        /// Adds one route to the table, with its handler and the module it belongs to.
        private mutating func add(_ handler: RouteHandler, ownedBy owner: ModuleID?) throws(AppError) {
            try table.add(handler.pattern)
            handlers[handler.pattern.name] = handler
            owners[handler.pattern.name] = owner
        }
    }
}
