import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitLanguage
import NamusKitRendererTesting
import NamusKitTesting
import Testing
@testable import NamusKitRenderer

// Expectations stay on one line each, so a case reads as the request it expects.
// swiftlint:disable line_length

/// Backend requests sent through NamusKitAPI's `APIClient`: the path goes under the client's base URL encoded once,
/// the body as JSON, a write takes from the budget and isn't retried unless it's safe to send twice, and a backend
/// with no client fails.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct APIBackendClientTests {
    func shop() async throws -> ValidatedApp {
        try await TestLoader.load(try ExampleProjects.contents("shop"), adapters: try TestRegistrations.adapters())
    }

    func client(_ server: StubServer) -> APIClient {
        APIClient(baseURL: server.baseURL, route: server.makeRoute(), timeout: nil, clock: ImmediateClock())
    }

    @Test func aPathArgumentIsEncodedOnceAndStaysInItsSegment() async throws {
        let server = StubServer(responses: [try .json(["id": "a/b%2Fc"])])
        let request = try #require(BackendRequest(endpoint: "shop.product", arguments: ["id": .string("a/b%2Fc")], in: try await shop()))
        let body = try await APIBackendClient(clients: ["shop": client(server)]).send(request)
        #expect(!body.isEmpty)
        let sent = try #require(server.requests.first)
        #expect(sent.method == .get)
        #expect(sent.url.path(percentEncoded: true) == "/products/a%2Fb%252Fc")
    }

    @Test func aWriteGoesAsJSONAndIsntRetriedUnlessItsSafeToSendTwice() async throws {
        let server = StubServer(responses: [.status(503), .status(503), try .json(["lineCount": 1])])
        let backends = APIBackendClient(clients: ["shop": client(server)])
        let app = try await shop()
        let add = try #require(BackendRequest(endpoint: "shop.addToCart", arguments: ["productID": .string("p-1"), "quantity": .integer(1)], in: app))
        await #expect(throws: APIError.self) { try await backends.send(add) }
        let sent = try #require(server.requests.first)
        #expect(server.requests.count == 1)
        #expect(sent.method == .post && sent.url.path() == "/cart/lines")
        #expect(sent.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(String(decoding: sent.body, as: UTF8.self) == #"{"productID":"p-1","quantity":1}"#)

        let products = try #require(BackendRequest(endpoint: "shop.products", arguments: [:], in: app))
        _ = try await backends.send(products)
        #expect(server.requests.count == 3)
    }

    /// A project whose one endpoint declares a timeout of its own, 90 seconds.
    static let slowProject = MiniProject.home(
        manifest: #""backends": { "api": { "baseURL": "https://api.example.com/v1/", "route": "direct" } }"#,
        body: #"{ "type": "Spacer" }"#
    )
    .with("data/items.namus.json", #"{ "namus": "0.1", "kind": "data", "id": "items", "endpoints": { "list": { "backend": "api", "method": "GET", "path": ["items"], "response": "string", "timeout": "PT90S" } } }"#)

    /// An endpoint's own `timeout` replaces the client's for each attempt: a server that never answers is given up on
    /// once that time has passed, not the client's own hour.
    @Test func anEndpointsOwnTimeoutReplacesTheClients() async throws {
        let app = try await TestLoader.load(Self.slowProject.contents, adapters: try TestRegistrations.adapters())
        let request = try #require(BackendRequest(endpoint: "items.list", arguments: [:], in: app))
        #expect(request.timeout == .seconds(90))
        let clock = ManualClock()
        let server = StubServer(responses: [.noAnswer], clock: clock)
        let client = APIClient(baseURL: server.baseURL, route: server.makeRoute(), retryPolicy: .never, timeout: .seconds(3_600), clock: clock)
        let sending = Task { try await APIBackendClient(clients: ["api": client]).send(request) }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(90))
        let error = await #expect(throws: APIError.self) { try await sending.value }
        let timedOut = if case .timedOut? = error { true } else { false }
        #expect(timedOut, "The client failed with \(String(describing: error)), not its timeout")
    }

    /// The client stops reading a body once it's longer than the request allows, so a body that large never fills
    /// memory, and the request fails.
    @Test func aBodyLongerThanTheRequestAllowsIsntReadPastIt() async throws {
        let server = StubServer(responses: [.status(200, body: Data(repeating: 1, count: 5))])
        let request = BackendRequest(endpoint: "shop.products", backend: "shop", method: .get, path: "products", query: [], body: nil, isWrite: false, isIdempotent: true, maximumResponseBytes: 4)
        let error = await #expect(throws: APIError.self) { try await APIBackendClient(clients: ["shop": client(server)]).send(request) }
        let tooLarge = if case .responseTooLarge? = error { true } else { false }
        #expect(tooLarge, "The client failed with \(String(describing: error)), not as too large")
    }

    @Test func aBackendWithNoClientFails() async throws {
        let sink = InMemoryLogSink()
        let request = try #require(BackendRequest(endpoint: "shop.products", arguments: [:], in: try await shop()))
        let backends = APIBackendClient(clients: [:], log: Log(category: "app", sink: sink, minimumLevel: .debug))
        await #expect(throws: RendererError.noBackendClient("shop")) { try await backends.send(request) }
        #expect(sink.entries.map { "\($0.level) \($0.category): \($0.message)" } == ["error renderer.backends: Couldn't send shop.products: no client sends to shop"])
    }
}
