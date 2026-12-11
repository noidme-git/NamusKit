import Foundation
import NamusKitCore

/// The routes an app opens, and the check every incoming link goes through before it becomes a ``Route``.
///
/// Every link is untrusted input, whether a URL the system opened, a QR code or a notification's payload: the table
/// accepts only the app's own schemes and hosts, refuses anything malformed or longer than it reads, and checks each
/// parameter against its route's rules. What a handler gets is a route with typed values, never the link's text.
///
/// ```swift
/// var table = RouteTable(origins: LinkOrigins(schemes: ["shop"], hosts: ["shop.example"]))
/// try table.add(RoutePattern("product", path: "products/{id}", parameters: ["id": .integer(in: 1...)]))
/// let route = try table.route(for: URL(string: "shop://products/42")!)
/// route.integer("id") // 42
/// ```
///
/// A link is refused when it is longer than 2,048 bytes, has more than 16 path segments or 32 query items, has a user,
/// password or port, an empty, `.` or `..` path segment, an encoded slash in a segment, a repeated query item, bad
/// percent-encoding, or a control or invisible formatting character anywhere. Query items no route reads are ignored.
/// A query is read as a URL's, not as a web form's: `+` stays a plus sign, and a space is written `%20`.
///
/// The table writes to the log under "app.routes": at debug each route added and each link matched, by route name;
/// at warning each link refused, with the reason; at error each pattern refused. Never a link's text or a parameter's
/// value.
public struct RouteTable: Sendable {
    /// The longest link read, in bytes of its text.
    static let maximumLinkLength = 2_048
    /// The most path segments a link may have.
    static let maximumSegments = 16
    /// The most query items a link may have.
    static let maximumQueryItems = 32

    /// A route's pattern, read into segments.
    private struct Entry: Sendable {
        let pattern: RoutePattern
        let segments: [RouteSegment]
        /// The query parameters the route reads, by name, in a fixed order.
        let query: [(name: String, rule: RouteParameter)]

        /// The segments with parameter names left out: two routes with one shape match the same links.
        var shape: [String?] {
            segments.map { segment in
                if case .literal(let text) = segment { text } else { nil }
            }
        }

        /// Literal segments before parameters, position by position, so a more specific route is tried first.
        var specificity: [Int] {
            segments.map { segment in
                if case .literal = segment { 0 } else { 1 }
            }
        }
    }

    /// Where links are accepted from.
    public let origins: LinkOrigins
    /// The routes, most specific first.
    private var entries: [Entry] = []
    private let log: Log

    /// Creates an empty table.
    ///
    /// - Parameters:
    ///   - origins: The schemes and hosts links are accepted from. None by default, so only paths are read.
    ///   - log: Where the table writes what it matched and refused.
    public init(origins: LinkOrigins = LinkOrigins(), log: Log = .disabled) {
        var log = log
        log.category = "app.routes"
        self.origins = origins
        self.log = log
    }

    /// The patterns added, most specific first.
    public var patterns: [RoutePattern] {
        entries.map(\.pattern)
    }

    /// Adds a route.
    ///
    /// - Throws: ``AppError/invalidRoute(_:)`` when the pattern can't be used: an empty name, a path parameter it
    ///   doesn't describe or marks optional, a parameter named twice, or a segment that's empty, `.`, `..`, or holds
    ///   anything but letters, digits, `-`, `_`, `.` and `~`; ``AppError/duplicateRoute(_:)`` when another route has
    ///   its name or matches the same links.
    public mutating func add(_ pattern: RoutePattern) throws(AppError) {
        let entry: Entry
        do throws(AppError) {
            entry = try Self.entry(for: pattern)
            if entries.contains(where: { $0.pattern.name == pattern.name || $0.shape == entry.shape }) {
                throw AppError.duplicateRoute(pattern.name)
            }
        } catch {
            log.error("refused the route \(public: pattern.name): \(error)")
            throw error
        }
        // After every route as specific or more, so routes equally specific keep the order they were added in.
        let index = entries.firstIndex { entry.specificity.lexicographicallyPrecedes($0.specificity) }
        entries.insert(entry, at: index ?? entries.endIndex)
        log.debug("added the route \(public: pattern.name)")
    }

    /// The route `url` leads to.
    ///
    /// - Parameters:
    ///   - url: The link, from outside the app: its scheme and host are checked against ``origins``.
    ///   - source: Where it came from. A URL the system opened by default.
    /// - Throws: ``AppError/linkTooLong``, ``AppError/unacceptedLink``, ``AppError/malformedLink``,
    ///   ``AppError/unknownRoute``, ``AppError/invalidParameter(route:parameter:)`` or
    ///   ``AppError/missingParameter(route:parameter:)``.
    public func route(for url: URL, from source: LinkSource = .url) throws(AppError) -> Route {
        do throws(AppError) {
            guard url.absoluteString.utf8.count <= Self.maximumLinkLength else { throw AppError.linkTooLong }
            guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                let scheme = components.scheme?.lowercased()
            else { throw AppError.malformedLink }
            guard components.user == nil, components.password == nil, components.port == nil else {
                throw AppError.malformedLink
            }
            var path: [Substring]
            if origins.schemes.contains(scheme) {
                // A custom scheme's host is the path's first segment: shop://orders/42 is orders/42.
                let host = components.percentEncodedHost ?? ""
                path = try Self.segments(of: components.percentEncodedPath)
                if !host.isEmpty {
                    path.insert(Substring(host), at: 0)
                }
            } else if scheme == "https", let host = components.percentEncodedHost?.lowercased(),
                origins.hosts.contains(host) {
                path = try Self.segments(of: components.percentEncodedPath)
            } else {
                throw AppError.unacceptedLink
            }
            let query = try Self.query(of: components.percentEncodedQueryItems ?? [])
            return try match(path: Self.decoded(path), query: query, source: source)
        } catch {
            throw refused(error, from: source)
        }
    }

    /// The route a path leads to, such as one a notification's payload carries.
    ///
    /// - Parameters:
    ///   - path: The path, without scheme or host, percent-encoded as in a URL, such as `"orders/42"`.
    ///   - query: The query parameters, as plain text, not percent-encoded.
    ///   - source: Where it came from.
    /// - Throws: ``AppError/linkTooLong``, ``AppError/malformedLink``, ``AppError/unknownRoute``,
    ///   ``AppError/invalidParameter(route:parameter:)`` or ``AppError/missingParameter(route:parameter:)``.
    public func route(
        forPath path: String,
        query: [String: String] = [:],
        from source: LinkSource
    ) throws(AppError) -> Route {
        do throws(AppError) {
            let length = query.reduce(path.utf8.count) { $0 + $1.key.utf8.count + $1.value.utf8.count + 2 }
            guard length <= Self.maximumLinkLength else { throw AppError.linkTooLong }
            let isWellFormed = query.allSatisfy { name, value in
                !name.isEmpty && !Self.hasRefusedScalar(name) && !Self.hasRefusedScalar(value)
            }
            guard query.count <= Self.maximumQueryItems, isWellFormed else { throw AppError.malformedLink }
            return try match(path: Self.decoded(Self.segments(of: path)), query: query, source: source)
        } catch {
            throw refused(error, from: source)
        }
    }

    // MARK: Matching

    /// The first route, most specific first, whose path and query `path` and `query` satisfy. Without one, the
    /// reason the most specific route whose literals matched refused them, or ``AppError/unknownRoute``.
    private func match(path: [String], query: [String: String], source: LinkSource) throws(AppError) -> Route {
        guard path.count <= Self.maximumSegments else { throw .malformedLink }
        var failure: AppError?
        for entry in entries where entry.segments.count == path.count {
            switch Self.values(of: entry, path: path, query: query) {
            case nil:
                continue
            case .failure(let refusal)?:
                failure = failure ?? refusal
            case .success(let values)?:
                log.debug("matched the route \(public: entry.pattern.name) from \(public: source)")
                return Route(name: entry.pattern.name, parameters: values, scene: entry.pattern.scene, source: source)
            }
        }
        throw failure ?? .unknownRoute
    }

    /// The parameters `path` and `query` give `entry`; nil when the path's literals don't match it, and the reason
    /// when a parameter's rules refuse its value or a required one is missing.
    private static func values(
        of entry: Entry,
        path: [String],
        query: [String: String]
    ) -> Result<[String: RouteValue], AppError>? {
        let name = entry.pattern.name
        var values: [String: RouteValue] = [:]
        var refusal: AppError?
        for (segment, text) in zip(entry.segments, path) {
            switch segment {
            case .literal(let literal):
                guard asciiLowercased(text) == literal else { return nil }
            case .parameter(let parameter):
                if let value = entry.pattern.parameters[parameter]?.value(from: text) {
                    values[parameter] = value
                } else {
                    refusal = refusal ?? .invalidParameter(route: name, parameter: parameter)
                }
            }
        }
        if let refusal {
            return .failure(refusal)
        }
        for (parameter, rule) in entry.query {
            guard let text = query[parameter] else {
                if rule.isOptional { continue }
                return .failure(.missingParameter(route: name, parameter: parameter))
            }
            guard let value = rule.value(from: text) else {
                return .failure(.invalidParameter(route: name, parameter: parameter))
            }
            values[parameter] = value
        }
        return .success(values)
    }

    /// `text` with only ASCII A to Z lowered, so a literal has one spelling but for its case: a letter outside ASCII
    /// that lowers to an ASCII one, such as the Kelvin sign to `k`, never matches.
    private static func asciiLowercased(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { scalar in
            ("A"..."Z").contains(scalar) ? Unicode.Scalar(UInt8(scalar.value) + 32) : scalar
        }))
    }

    /// Logs a refused link and hands its error back.
    private func refused(_ error: AppError, from source: LinkSource) -> AppError {
        log.warning("refused a link from \(public: source): \(error)")
        return error
    }

    // MARK: Reading links

    /// A percent-encoded path's segments, leaving out one leading and one trailing slash.
    ///
    /// - Throws: ``AppError/malformedLink`` for an empty segment, as in `a//b`, or too many segments.
    private static func segments(of path: String) throws(AppError) -> [Substring] {
        var parts = path.split(separator: "/", omittingEmptySubsequences: false)
        if parts.first?.isEmpty == true {
            parts.removeFirst()
        }
        if parts.last?.isEmpty == true {
            parts.removeLast()
        }
        guard parts.count <= maximumSegments, !parts.contains(where: \.isEmpty) else { throw .malformedLink }
        return parts
    }

    /// The segments with their percent-encoding undone.
    ///
    /// - Throws: ``AppError/malformedLink`` for bad percent-encoding, an encoded slash, a `.` or `..` segment, or a
    ///   control or invisible formatting character.
    private static func decoded(_ segments: [Substring]) throws(AppError) -> [String] {
        var result: [String] = []
        for segment in segments {
            guard let text = String(segment).removingPercentEncoding,
                !text.isEmpty, !text.contains("/"), text != ".", text != "..", !hasRefusedScalar(text)
            else { throw .malformedLink }
            result.append(text)
        }
        return result
    }

    /// The query items by name, their percent-encoding undone; an item without a value has an empty one, which no
    /// parameter accepts.
    ///
    /// - Throws: ``AppError/malformedLink`` for too many items, an empty or repeated name, bad percent-encoding, or a
    ///   control or invisible formatting character.
    private static func query(of items: [URLQueryItem]) throws(AppError) -> [String: String] {
        guard items.count <= maximumQueryItems else { throw .malformedLink }
        var query: [String: String] = [:]
        for item in items {
            guard let name = item.name.removingPercentEncoding,
                let value = (item.value ?? "").removingPercentEncoding,
                !name.isEmpty, query[name] == nil, !hasRefusedScalar(name), !hasRefusedScalar(value)
            else { throw .malformedLink }
            query[name] = value
        }
        return query
    }

    /// Whether `text` holds a character no link may hold (see `RouteParameter.isRefused(_:)`).
    private static func hasRefusedScalar(_ text: String) -> Bool {
        text.unicodeScalars.contains(where: RouteParameter.isRefused)
    }

    // MARK: Reading patterns

    /// The pattern read into segments and query parameters.
    private static func entry(for pattern: RoutePattern) throws(AppError) -> Entry {
        let invalid = AppError.invalidRoute(pattern.name)
        guard !pattern.name.isEmpty, !hasRefusedScalar(pattern.name) else { throw invalid }
        var parts = pattern.path.split(separator: "/", omittingEmptySubsequences: false)
        if parts.first?.isEmpty == true {
            parts.removeFirst()
        }
        if parts.last?.isEmpty == true {
            parts.removeLast()
        }
        guard parts.count <= maximumSegments else { throw invalid }
        var segments: [RouteSegment] = []
        var pathParameters = Set<String>()
        for part in parts {
            if part.hasPrefix("{"), part.hasSuffix("}"), part.count > 2 {
                let name = String(part.dropFirst().dropLast())
                guard
                    name.unicodeScalars.allSatisfy(isNameScalar),
                    let rule = pattern.parameters[name], !rule.isOptional,
                    pathParameters.insert(name).inserted
                else { throw invalid }
                segments.append(.parameter(name))
            } else {
                guard !part.isEmpty, part != ".", part != "..", part.unicodeScalars.allSatisfy(isLiteralScalar) else {
                    throw invalid
                }
                segments.append(.literal(asciiLowercased(String(part))))
            }
        }
        for name in pattern.parameters.keys where !pathParameters.contains(name) {
            guard !name.isEmpty, name.unicodeScalars.allSatisfy(isNameScalar) else { throw invalid }
        }
        let query = pattern.parameters
            .filter { !pathParameters.contains($0.key) }
            .sorted { $0.key < $1.key }
            .map { (name: $0.key, rule: $0.value) }
        return Entry(pattern: pattern, segments: segments, query: query)
    }

    /// Letters, digits, `-` and `_`, in ASCII: a parameter's name.
    private static func isNameScalar(_ scalar: Unicode.Scalar) -> Bool {
        RouteParameter.isTokenScalar(scalar)
    }

    /// A parameter name's characters, `.` and `~`: what a URL path's segment holds without percent-encoding.
    private static func isLiteralScalar(_ scalar: Unicode.Scalar) -> Bool {
        isNameScalar(scalar) || scalar == "." || scalar == "~"
    }
}

/// A segment of a route's path: a literal, in lower case, or a named parameter.
private enum RouteSegment: Sendable, Hashable {
    case literal(String)
    case parameter(String)
}
