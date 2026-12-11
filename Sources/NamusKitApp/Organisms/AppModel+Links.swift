import Foundation
import NamusKitCore

extension AppModel {
    /// Opens the route a URL leads to, such as one from `onOpenURL`, a universal link or a scanned code.
    ///
    /// The URL is untrusted input: it's checked against the app's link origins and its route's rules before anything
    /// opens (see ``RouteTable``). While the app is starting, the route waits and opens when start-up ends; a later
    /// link replaces it.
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

    /// Opens the route a path leads to, such as one a notification's payload carries.
    ///
    /// - Parameters:
    ///   - path: The path, without scheme or host, percent-encoded as in a URL, such as `"orders/42"`.
    ///   - query: The query parameters, as plain text.
    ///   - source: Where it came from, such as ``LinkSource/notification``.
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

    /// Opens a route through its handler, such as one the app made to navigate the way a link would.
    ///
    /// The route opens only while the app runs, and only while the module that registered it runs.
    ///
    /// - Returns: Whether the route opened, waits for start-up, or was refused, and why.
    @discardableResult
    public func open(_ route: Route) async -> LinkOutcome {
        guard let handler = handlers[route.name] else {
            routeLog.warning("refused a route from \(public: route.source): no route has its name")
            return .rejected(.unknownRoute)
        }
        let owner = routeOwners[route.name]
        let ownerName = owner?.rawValue ?? "app"
        switch phase {
        case .idle, .starting:
            if pendingRoute != nil {
                routeLog.notice("the route \(public: route.name) replaced the one waiting for start-up")
            }
            pendingRoute = route
            routeLog.info("the route \(public: route.name) of \(public: ownerName) waits for start-up")
            return .deferred(route)
        case .stopping, .stopped, .misconfigured:
            routeLog.warning("refused the route \(public: route.name) of \(public: ownerName): the app isn't running")
            return .rejected(.routeUnavailable(route.name))
        case .running:
            break
        }
        if let owner, statuses[owner]?.isStarted != true {
            routeLog.warning("refused the route \(public: route.name): \(public: owner) isn't running")
            return .rejected(.routeUnavailable(route.name))
        }
        routeLog.info("opened the route \(public: route.name) of \(public: ownerName) from \(public: route.source)")
        await handler.open(route)
        return .opened(route)
    }

    /// Opens the route that waited for start-up, now it has ended.
    func openPendingRoute() async {
        guard let route = pendingRoute else { return }
        pendingRoute = nil
        routeLog.debug("opening the route \(public: route.name), which waited for start-up")
        await open(route)
    }
}
