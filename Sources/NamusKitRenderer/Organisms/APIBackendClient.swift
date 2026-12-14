import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitLanguage

/// Sends a running app's backend requests through NamusKitAPI's `APIClient`, one client for each backend the app's
/// manifest names.
///
/// Set each client up as the manifest's entry for its backend says: its base URL, the credential it names attached by
/// middleware such as an `AuthorizationMiddleware`, its network route, and a `WriteBudget` when the backend paces
/// writes. A request's path and query go under the client's base URL as they are, its body as JSON; a request that
/// writes takes from the client's write budget, only one that's safe to send twice is retried by the client's retry
/// policy, and an endpoint's own `timeout` replaces the client's for each attempt. A request to a backend with no
/// client fails with ``RendererError/noBackendClient(_:)``.
///
/// The client reads a body no further than the request's `maximumResponseBytes`, so a body that large never fills
/// memory: a longer one fails the request with `APIError.responseTooLarge`.
///
/// ```swift
/// let shop = APIClient(
///     baseURL: URL(string: "https://api.shop.example/v1/")!,
///     middleware: [AuthorizationMiddleware.bearer { try await session.accessToken() }],
///     writeBudget: WriteBudget(burst: 20, refillPerSecond: 2),
///     log: log
/// )
/// let configuration = RendererConfiguration(backends: APIBackendClient(clients: ["shop": shop], log: log))
/// ```
///
/// It writes under "renderer.backends": at debug each request, by endpoint, and at error a request to a backend with
/// no client. The clients write their own requests under "api".
public struct APIBackendClient: BackendClient {
    private let clients: [Identifier: APIClient]
    private let log: Log

    /// A client sending each backend's requests through its client in `clients`, by the backend's name in the
    /// manifest.
    ///
    /// - Parameters:
    ///   - clients: The client for each backend.
    ///   - log: Where the requests are noted.
    public init(clients: [Identifier: APIClient], log: Log = .disabled) {
        self.clients = clients
        var log = log
        log.category = "renderer.backends"
        self.log = log
    }

    /// Sends `request` through its backend's client, and returns the response's body as it came, no longer than the
    /// request's `maximumResponseBytes`.
    ///
    /// - Throws: ``RendererError/noBackendClient(_:)`` when no client sends to the request's backend, and otherwise
    ///   the client's `APIError`, such as `responseTooLarge` for a longer body.
    public func send(_ request: BackendRequest) async throws -> Data {
        guard let client = clients[request.backend] else {
            log.error("Couldn't send \(public: request.endpoint): no client sends to \(public: request.backend)")
            throw RendererError.noBackendClient(request.backend)
        }
        var endpoint = Endpoint<Data>(
            method: request.method,
            path: request.path,
            query: request.query,
            body: request.body.map { .data($0, contentType: "application/json") }
        )
        endpoint.isWrite = request.isWrite
        endpoint.isIdempotent = request.isIdempotent
        endpoint.timeout = request.timeout
        endpoint.maximumResponseBytes = request.maximumResponseBytes
        log.debug("Sending \(public: request.endpoint) to \(public: request.backend)")
        return try await client.send(endpoint)
    }
}
