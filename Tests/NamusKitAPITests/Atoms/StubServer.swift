import Foundation
import Synchronization
@testable import NamusKitAPI

/// What the stub server answers one request with.
enum StubReply: Sendable {
    /// An answer with a status code, headers and a body.
    case status(Int, headers: [String: String] = [:], body: Data = Data())

    /// No answer: the transfer fails with this error, as when the network fails.
    case failure(URLError.Code)

    /// No answer at all until the request is cancelled.
    case hang

    /// An answer with a status code that sends `body`, then nothing more until the request is cancelled: a body that
    /// never ends. It says its content type, since a session holds back an answer without one until it has enough of
    /// the body to guess the type, or the body ends.
    case unfinished(Int, body: Data)

    /// A 302 (Found) to `location`: the session asks the client's redirect guard how to follow it, then sends the
    /// request it gives to `location`, whose own stub server answers; when the guard refuses it, the 302 is the
    /// answer.
    case redirect(location: URL)
}

/// A request as the stub server saw it.
struct SeenRequest: Sendable {
    let method: String
    let url: URL
    let headers: [String: String]
    let body: Data

    init(_ request: URLRequest) {
        method = request.httpMethod ?? "GET"
        url = request.url ?? URL(filePath: "/")
        headers = request.allHTTPHeaderFields ?? [:]
        body = Self.body(of: request)
    }

    /// The value of the header field `name`, matched without regard to case.
    func header(_ name: String) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    /// The body, which URLSession hands a URL protocol as a stream.
    private static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else {
            return Data()
        }
        stream.open()
        defer { stream.close() }
        var body = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            body.append(buffer, count: count)
        }
        return body
    }
}

/// A fake HTTP server for one test, reached only through ``StubURLProtocol``: no request leaves the process.
///
/// Every server has a host of its own, so tests running in parallel never share answers.
final class StubServer: Sendable {
    private struct Watcher {
        let count: Int
        let continuation: CheckedContinuation<Void, Never>
    }

    private struct State {
        var replies: [StubReply]
        var otherwise: StubReply
        var requests: [SeenRequest] = []
        var watchers: [Watcher] = []
    }

    /// The server's host, unique to it.
    let host = "\(UUID().uuidString.lowercased()).test"

    private let state: Mutex<State>

    /// A server that answers with `replies` in turn, then with `otherwise` every time.
    init(_ replies: [StubReply] = [], otherwise: StubReply = .status(200)) {
        state = Mutex(State(replies: replies, otherwise: otherwise))
        StubURLProtocol.register(self)
    }

    /// A base URL on this server, with a path that endpoints go under.
    var baseURL: URL {
        URL(string: "https://\(host)/v1/") ?? URL(filePath: "/")
    }

    /// A direct route whose requests stub servers answer.
    func route() -> DirectRoute {
        DirectRoute { configuration in
            configuration.protocolClasses = [StubURLProtocol.self]
        }
    }

    /// Adds `reply` after the replies still to give, for a reply that needs the server's own URL.
    func queue(_ reply: StubReply) {
        state.withLock { $0.replies.append(reply) }
    }

    /// The requests the server has seen, in order.
    var requests: [SeenRequest] {
        state.withLock { $0.requests }
    }

    /// Returns once the server has seen `count` requests.
    func waitForRequests(_ count: Int) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let seen = state.withLock { state in
                guard state.requests.count < count else { return true }
                state.watchers.append(Watcher(count: count, continuation: continuation))
                return false
            }
            if seen {
                continuation.resume()
            }
        }
    }

    /// Records `request` and gives the answer for it.
    func reply(to request: SeenRequest) -> StubReply {
        let (reply, ready) = state.withLock { state in
            state.requests.append(request)
            let seen = state.requests.count
            let reply = state.replies.isEmpty ? state.otherwise : state.replies.removeFirst()
            let ready = state.watchers.filter { $0.count <= seen }.map(\.continuation)
            state.watchers.removeAll { $0.count <= seen }
            return (reply, ready)
        }
        ready.forEach { $0.resume() }
        return reply
    }
}

/// Answers each request from the ``StubServer`` registered for its host.
final class StubURLProtocol: URLProtocol {
    private static let servers = Mutex<[String: StubServer]>([:])

    static func register(_ server: StubServer) {
        servers.withLock { $0[server.host] = server }
    }

    override static func canInit(with request: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let seen = SeenRequest(request)
        guard let url = request.url, let host = url.host(), let server = Self.servers.withLock({ $0[host] }) else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        switch server.reply(to: seen) {
        case .status(let code, let headers, let body):
            let response = HTTPURLResponse(url: url, statusCode: code, httpVersion: "HTTP/1.1", headerFields: headers)
            guard let response else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        case .unfinished(let code, let body):
            let fields = ["Content-Type": "application/json"]
            let response = HTTPURLResponse(url: url, statusCode: code, httpVersion: "HTTP/1.1", headerFields: fields)
            guard let response else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
        case .failure(let code):
            client?.urlProtocol(self, didFailWithError: URLError(code))
        case .hang:
            break
        case .redirect(let location):
            let fields = ["Location": location.absoluteString]
            let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: fields)
            guard let response else {
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            var redirected = request
            redirected.url = location
            client?.urlProtocol(self, wasRedirectedTo: redirected, redirectResponse: response)
            // A session that follows the redirect stops this load and starts another; one that refuses it takes the
            // redirect's own answer as the request's answer, as with a real server.
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data())
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}
