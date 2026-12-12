import Foundation
import NamusKitAPI
import NamusKitLanguage
import NamusKitWire

extension BackendRequest {
    /// The request to the endpoint `name` of `app` with `arguments`, each already checked against its parameter: its
    /// path and query as NamusKitLanguage composes them, under the backend's base URL, and its body, canonical JSON of
    /// the declared keys, each holding its parameter's value; nil when the endpoint doesn't exist, the URL can't be
    /// composed, or an argument has no JSON form.
    ///
    /// NamusKitLanguage is the one place a value becomes URL text: the path and query are read back from the URL it
    /// composes, each segment and each query value decoded to the text it encoded, so a client encodes it once again
    /// as it sends it, the same way.
    init?(endpoint name: QualifiedName, arguments: [Identifier: Value], in app: ValidatedApp) {
        guard let endpoint = app.endpoint(named: name),
              let base = app.manifest.backends[endpoint.backend]?.baseURL,
              let url = try? app.url(for: name, arguments: arguments),
              let parts = Self.parts(of: url, under: base) else { return nil }
        var body: Data?
        if !endpoint.body.isEmpty {
            var object: [String: JSONValue] = [:]
            for (key, parameter) in endpoint.body {
                guard let json = ValueJSON.json(of: arguments[parameter] ?? .null, durations: .text) else { return nil }
                object[key.rawValue] = json
            }
            guard let encoded = try? CanonicalJSONEncoder().encode(JSONValue.object(object)) else { return nil }
            body = encoded
        }
        let limits = app.limits
        self.init(
            endpoint: name,
            backend: endpoint.backend,
            method: HTTPMethod(rawValue: endpoint.method.rawValue),
            path: parts.path,
            query: parts.query,
            body: body,
            isWrite: endpoint.isWrite,
            isIdempotent: endpoint.isIdempotent ?? [.get, .put, .delete].contains(endpoint.method),
            maximumResponseBytes: min(
                endpoint.maximumResponseBytes ?? limits.responseBytes,
                limits.declaredResponseBytes
            ),
            timeout: endpoint.timeout
        )
    }

    /// The path under `base` and the query of `url`, each segment and each name and value decoded to its text; nil
    /// when `url` isn't under `base` or holds text that doesn't decode.
    private static func parts(of url: URL, under base: URL) -> (path: RequestPath, query: [URLQueryItem])? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let basePath = base.path(percentEncoded: true)
        let encodedPath = components.percentEncodedPath
        guard encodedPath.hasPrefix(basePath) else { return nil }
        let rest = encodedPath.dropFirst(basePath.count)
        var path: RequestPath = ""
        if !rest.isEmpty {
            for (index, segment) in rest.split(separator: "/", omittingEmptySubsequences: false).enumerated() {
                guard let text = segment.removingPercentEncoding else { return nil }
                path = index == 0 ? "\(text)" : "\(path)/\(text)"
            }
        }
        return (path, components.queryItems ?? [])
    }
}
