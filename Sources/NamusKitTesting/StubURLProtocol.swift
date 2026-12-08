import Foundation
import Synchronization

/// Answers each request from the ``StubServer`` whose host it's sent to.
///
/// A session creates its URL protocols itself, from the classes in its configuration, so a protocol can reach a server
/// only through a table the class keeps. The table holds servers weakly, by their unique hosts, and a server leaves it
/// when it's released; no request ever reaches the network.
final class StubURLProtocol: URLProtocol {
    private struct WeakServer {
        weak var server: StubServer?
    }

    private static let servers = Mutex<[String: WeakServer]>([:])

    /// The delayed answer under way, cancelled when the session stops loading.
    private let delivery = Mutex<Task<Void, Never>?>(nil)

    /// Makes `server` reachable at its host.
    static func register(_ server: StubServer) {
        servers.withLock { $0[server.host] = WeakServer(server: server) }
    }

    /// Makes the server at `host` unreachable.
    static func unregister(_ host: String) {
        servers.withLock { $0[host] = nil }
    }

    private static func server(for host: String) -> StubServer? {
        servers.withLock { $0[host]?.server }
    }

    override static func canInit(with request: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let host = request.url?.host(percentEncoded: false)?.lowercased(), let server = Self.server(for: host)
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        let response = server.respond(to: RecordedRequest(request))
        guard response.delay > .zero else {
            deliver(response.outcome)
            return
        }
        // URLProtocol isn't Sendable, but its client may be called from any thread, and the task touches the protocol
        // only to hand its client the answer, unless the session has stopped loading and cancelled it first.
        nonisolated(unsafe) let loading = self
        let task = Task {
            do {
                try await server.sleep(for: response.delay)
            } catch {
                return
            }
            loading.deliver(response.outcome)
        }
        delivery.withLock { $0 = task }
    }

    override func stopLoading() {
        delivery.withLock { $0 }?.cancel()
    }

    /// Hands the session what the server does.
    private func deliver(_ outcome: StubResponse.Outcome) {
        guard let url = request.url else { return }
        switch outcome {
        case .answer(let status, let headers, let body):
            guard let response = HTTPURLResponse(
                url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers
            ) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .redirect(let location, let status):
            let fields = ["Location": location.absoluteString]
            guard let response = HTTPURLResponse(
                url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: fields
            ) else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            var redirected = request
            redirected.url = location
            if status == 303, request.httpMethod != "HEAD" {
                redirected.httpMethod = "GET"
                redirected.httpBody = nil
                redirected.httpBodyStream = nil
            }
            client?.urlProtocol(self, wasRedirectedTo: redirected, redirectResponse: response)
        case .noAnswer:
            break
        }
    }
}
