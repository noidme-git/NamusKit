import Foundation
import NamusKitCore

extension AppModel {
    /// Opens the route a URL leads to, such as one from `onOpenURL`, a universal link or a scanned code.
    ///
    /// The URL is untrusted input: it's checked against the app's link origins and its route's rules before anything
    /// opens (see ``RouteTable``). A route whose module hasn't started yet waits while the app starts, or retries
    /// modules, and opens when that ends; a later link replaces it. A route whose module runs opens at once.
    ///
    /// - Parameters:
    ///   - url: The link.
    ///   - source: Where it came from. A URL the system opened by default.
    /// - Returns: Whether the route opened, waits for start-up, or was refused, and why.
    @discardableResult
    public func open(_ url: URL, from source: LinkSource = .url) async -> LinkOutcome {
        let route: Route
        do throws(AppError) {
            route = try routes.route(for: url, from: source)
        } catch {
            return .rejected(error)
        }
        return await open(route)
    }

    /// Opens the route a path leads to, such as one a notification's payload carries, or one the app opens itself
    /// the way a link would.
    ///
    /// The path and query go through the same checks as a URL's, so a handler only ever gets a route whose
    /// parameters its rules accepted.
    ///
    /// ```swift
    /// await model.open(path: "orders/1042", query: ["receipt": "true"], from: .notification)
    /// await model.open(path: "settings", from: .app)
    /// ```
    ///
    /// - Parameters:
    ///   - path: The path, without scheme or host, percent-encoded as in a URL, such as `"orders/42"`.
    ///   - query: The query parameters, as plain text.
    ///   - source: Where it came from, such as ``LinkSource/notification``, or ``LinkSource/app`` for the app's own
    ///     navigation.
    /// - Returns: Whether the route opened, waits for start-up, or was refused, and why.
    @discardableResult
    public func open(path: String, query: [String: String] = [:], from source: LinkSource) async -> LinkOutcome {
        let route: Route
        do throws(AppError) {
            route = try routes.route(forPath: path, query: query, from: source)
        } catch {
            return .rejected(error)
        }
        return await open(route)
    }

    /// Opens a route the table matched through its handler: at once when the app runs and so does the route's
    /// module, after start-up while that module may still start, and never otherwise.
    private func open(_ route: Route) async -> LinkOutcome {
        guard let handler = handlers[route.name] else {
            // The table only matches routes the model has a handler for.
            routeLog.error("refused the route \(public: route.name): it has no handler")
            return .rejected(.unknownRoute)
        }
        let owner = routeOwners[route.name]
        let ownerName = owner?.rawValue ?? "app"
        let isOwnerRunning = owner.map { statuses[$0]?.isStarted == true } ?? true
        switch phase {
        case .stopping, .stopped, .misconfigured:
            routeLog.warning("refused the route \(public: route.name) of \(public: ownerName): the app isn't running")
            return .rejected(.routeUnavailable(route.name))
        case .idle, .starting:
            return deferUntilStarted(route, of: ownerName)
        case .running where !isOwnerRunning && startTask != nil:
            // A retry is under way, and the route's module may be among the modules it tries.
            return deferUntilStarted(route, of: ownerName)
        case .running where !isOwnerRunning:
            routeLog.warning("refused the route \(public: route.name): \(public: ownerName) isn't running")
            return .rejected(.routeUnavailable(route.name))
        case .running:
            break
        }
        routeLog.info("opened the route \(public: route.name) of \(public: ownerName) from \(public: route.source)")
        await handler.open(route)
        return .opened(route)
    }

    /// Keeps `route` to open when start-up ends, in place of one kept before.
    private func deferUntilStarted(_ route: Route, of ownerName: String) -> LinkOutcome {
        if pendingRoute != nil {
            routeLog.notice("the route \(public: route.name) replaced the one waiting for start-up")
        }
        pendingRoute = route
        routeLog.info("the route \(public: route.name) of \(public: ownerName) waits for start-up")
        return .deferred(route)
    }

    /// Opens the route that waited for start-up, now it has ended.
    func openPendingRoute() async {
        guard let route = pendingRoute else { return }
        pendingRoute = nil
        routeLog.debug("opening the route \(public: route.name), which waited for start-up")
        _ = await open(route)
    }
}
