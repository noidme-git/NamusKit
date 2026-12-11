import NamusKitCore

/// What went wrong while the app put its modules together, started them, or opened a link.
///
/// Errors about the app's set of modules and routes are mistakes in code, found before anything starts; errors about
/// links are about untrusted input, and say what was wrong with it without repeating any of it.
///
/// The cases carry only names written in code (modules, capabilities, routes and their parameters), so a log writes
/// them in full, and ``description`` says in a sentence what to fix.
public enum AppError: Error, Sendable, Equatable, CustomStringConvertible, LoggableError {
    // MARK: The app's modules

    /// Two modules share an identifier.
    case duplicateModule(ModuleID)
    /// A module depends on a module the app doesn't have; `requiredBy` is nil when the app itself requires it.
    case missingModule(ModuleID, requiredBy: ModuleID?)
    /// A module depends on a capability no module provides.
    case missingProvider(capability: String, requiredBy: ModuleID)
    /// Several modules provide a capability that allows only one provider.
    case duplicateProvider(capability: String, modules: [ModuleID])
    /// One capability name is declared with different value types, or both with one and with many providers.
    case conflictingCapability(String)
    /// Modules depend on each other in a circle, listed from the first back to itself, as `a → b → a`.
    case dependencyCycle([ModuleID])

    // MARK: While modules start

    /// A module read a capability it didn't declare a dependency on, or under another value type.
    case undeclaredDependency(capability: String, module: ModuleID)
    /// A module provided a capability it didn't declare, or under another value type.
    case undeclaredCapability(capability: String, module: ModuleID)
    /// No module that provides the capability has started: it's missing, still to start, or failed.
    case capabilityUnavailable(String)

    // MARK: Routes

    /// A route's pattern can't be used: its path has a parameter it doesn't describe, an empty or unusual segment, or
    /// a path parameter marked optional.
    case invalidRoute(String)
    /// Two routes share a name, or match the same links.
    case duplicateRoute(String)

    // MARK: Links

    /// A link from a scheme or host the app doesn't accept.
    case unacceptedLink
    /// A link that isn't well formed: a user, password or port, an empty, dot or encoded-slash path segment, a
    /// repeated query item, a control character, bad percent-encoding, or too many parts.
    case malformedLink
    /// A link longer than the app reads.
    case linkTooLong
    /// A well-formed link no route matches.
    case unknownRoute
    /// A link that matches a route's path, but with a parameter value its rules refuse.
    case invalidParameter(route: String, parameter: String)
    /// A link that matches a route's path, but without one of its required query parameters.
    case missingParameter(route: String, parameter: String)
    /// A link to a route whose module isn't running.
    case routeUnavailable(String)

    /// What went wrong, in a sentence for a developer, naming the modules, capabilities and routes involved.
    public var description: String {
        switch self {
        case .duplicateModule(let id):
            "Two modules are named \(id)."
        case .missingModule(let id, let requiredBy?):
            "\(requiredBy) depends on the module \(id), which the app doesn't have."
        case .missingModule(let id, nil):
            "The app requires the module \(id), which it doesn't have."
        case .missingProvider(let capability, let requiredBy):
            "\(requiredBy) depends on the capability \(capability), which no module provides."
        case .duplicateProvider(let capability, let modules):
            "The capability \(capability) allows one provider, but \(Self.list(modules)) all provide it."
        case .conflictingCapability(let capability):
            "The capability \(capability) is declared with different value types or provider counts."
        case .dependencyCycle(let modules):
            "These modules depend on each other in a circle: \(modules.map(\.rawValue).joined(separator: " → "))."
        case .undeclaredDependency(let capability, let module):
            "\(module) read the capability \(capability) without declaring a dependency on it."
        case .undeclaredCapability(let capability, let module):
            "\(module) provided the capability \(capability) without declaring it."
        case .capabilityUnavailable(let capability):
            "No module that provides the capability \(capability) has started."
        case .invalidRoute(let route):
            "The route \(route) has a pattern that can't be used."
        case .duplicateRoute(let route):
            "The route \(route) has the name or the path of another route."
        case .unacceptedLink:
            "The link's scheme or host isn't one the app accepts."
        case .malformedLink:
            "The link isn't well formed."
        case .linkTooLong:
            "The link is longer than the app reads."
        case .unknownRoute:
            "No route matches the link."
        case .invalidParameter(let route, let parameter):
            "The link's \(parameter) isn't a valid value for the route \(route)."
        case .missingParameter(let route, let parameter):
            "The link has no \(parameter), which the route \(route) requires."
        case .routeUnavailable(let route):
            "The route \(route) belongs to a module that isn't running."
        }
    }

    /// What a log writes: the case and the names it carries, all written in code, never anything from a link.
    public var logDescription: String {
        switch self {
        case .duplicateModule(let id):
            "AppError.duplicateModule \(id)"
        case .missingModule(let id, let requiredBy):
            "AppError.missingModule \(id) requiredBy=\(requiredBy?.rawValue ?? "app")"
        case .missingProvider(let capability, let requiredBy):
            "AppError.missingProvider \(capability) requiredBy=\(requiredBy)"
        case .duplicateProvider(let capability, let modules):
            "AppError.duplicateProvider \(capability) modules=\(Self.list(modules))"
        case .conflictingCapability(let capability):
            "AppError.conflictingCapability \(capability)"
        case .dependencyCycle(let modules):
            "AppError.dependencyCycle \(modules.map(\.rawValue).joined(separator: "→"))"
        case .undeclaredDependency(let capability, let module):
            "AppError.undeclaredDependency \(capability) module=\(module)"
        case .undeclaredCapability(let capability, let module):
            "AppError.undeclaredCapability \(capability) module=\(module)"
        case .capabilityUnavailable(let capability):
            "AppError.capabilityUnavailable \(capability)"
        case .invalidRoute(let route):
            "AppError.invalidRoute \(route)"
        case .duplicateRoute(let route):
            "AppError.duplicateRoute \(route)"
        case .unacceptedLink:
            "AppError.unacceptedLink"
        case .malformedLink:
            "AppError.malformedLink"
        case .linkTooLong:
            "AppError.linkTooLong"
        case .unknownRoute:
            "AppError.unknownRoute"
        case .invalidParameter(let route, let parameter):
            "AppError.invalidParameter \(route).\(parameter)"
        case .missingParameter(let route, let parameter):
            "AppError.missingParameter \(route).\(parameter)"
        case .routeUnavailable(let route):
            "AppError.routeUnavailable \(route)"
        }
    }

    private static func list(_ modules: [ModuleID]) -> String {
        modules.map(\.rawValue).joined(separator: ", ")
    }
}
