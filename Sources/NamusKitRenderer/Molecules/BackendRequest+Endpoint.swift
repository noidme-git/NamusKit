import Foundation
import NamusKitLanguage
import NamusKitWire

extension BackendRequest {
    /// The request to the endpoint `name` of `app` with `arguments`, each already checked against its parameter: the
    /// URL composed by NamusKitLanguage, inside the backend's base URL, and the body, canonical JSON of the declared
    /// keys, each holding its parameter's value; nil when the endpoint doesn't exist, the URL can't be composed, or
    /// an argument has no JSON form.
    init?(endpoint name: QualifiedName, arguments: [Identifier: Value], in app: ValidatedApp) {
        guard let endpoint = app.endpoint(named: name),
              let url = try? app.url(for: name, arguments: arguments) else { return nil }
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
            method: endpoint.method,
            url: url,
            body: body,
            isWrite: endpoint.isWrite,
            isIdempotent: endpoint.isIdempotent ?? [.get, .put, .delete].contains(endpoint.method),
            maximumResponseBytes: min(
                endpoint.maximumResponseBytes ?? limits.responseBytes,
                limits.declaredResponseBytes
            )
        )
    }
}
