import Foundation
import Synchronization

/// Answers each request from the ``StubServer`` whose host it's sent to.
///
/// A session creates its URL protocols itself, from the classes in its configuration, so a protocol can reach a server
/// only through a table the class keeps. The table holds servers weakly, by their unique hosts, and a server leaves it
/// when it's released; no request ever reaches the network.
///
/// A session calls ``startLoading()`` and ``stopLoading()`` on one thread, its client thread, and expects every call to
/// the protocol's client on that thread too. A delayed answer waits on the server's clock in a task, then goes back to
/// the client thread's run loop to be handed over, where it checks first whether the session has stopped loading: the
/// check and ``stopLoading()`` can't interleave, so a stopped request never hears from the protocol again.
final class StubURLProtocol: URLProtocol {
    private struct WeakServer {
        weak var server: StubServer?
    }

    private static let servers = Mutex<[String: WeakServer]>([:])

    /// The delayed answer under way, cancelled when the session stops loading. Touched only on the client thread.
    private var pendingAnswer: Task<Void, Never>?
    /// Whether the session has stopped loading. Touched only on the client thread.
    private var isStopped = false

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
        let handOver = ClientThread.current.work { [self] in
            guard !isStopped else { return }
            deliver(response.outcome)
        }
        pendingAnswer = Task {
            do {
                try await server.sleep(for: response.delay)
            } catch {
                return
            }
            handOver.perform()
        }
    }

    override func stopLoading() {
        isStopped = true
        pendingAnswer?.cancel()
        pendingAnswer = nil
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
            finish(with: response, body: body)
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
            client?.urlProtocol(self, wasRedirectedTo: redirectedRequest(to: location, status: status),
                                redirectResponse: response)
            // A session that follows the redirect stops this load and starts another; one that refuses it takes the
            // redirect's own answer as the request's answer, as with a real server.
            finish(with: response, body: Data())
        case .noAnswer:
            break
        }
    }

    /// Hands the session `response` and `body`, and ends the load.
    private func finish(with response: HTTPURLResponse, body: Data) {
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    /// The request a redirect with `status` to `location` asks for: a 303 (See Other) turns any method but HEAD into a
    /// GET without a body, and so without the fields that describe one.
    private func redirectedRequest(to location: URL, status: Int) -> URLRequest {
        var redirected = request
        redirected.url = location
        if status == 303, request.httpMethod != "HEAD" {
            redirected.httpMethod = "GET"
            redirected.httpBody = nil
            redirected.httpBodyStream = nil
            redirected.setValue(nil, forHTTPHeaderField: "Content-Type")
            redirected.setValue(nil, forHTTPHeaderField: "Content-Length")
        }
        return redirected
    }
}

/// A thread's run loop, in the modes it was running in, to send work back to from another thread.
private struct ClientThread {
    let runLoop: CFRunLoop
    let modes: [CFRunLoopMode]

    /// The calling thread's run loop, in the default mode and the one it's running in now.
    static var current: ClientThread {
        var modes: [CFRunLoopMode] = [.defaultMode]
        if let present = RunLoop.current.currentMode, present != .default {
            modes.append(CFRunLoopMode(present.rawValue as CFString))
        }
        return ClientThread(runLoop: CFRunLoopGetCurrent(), modes: modes)
    }

    /// `body`, ready to be run on this thread from any other.
    func work(_ body: @escaping () -> Void) -> Work {
        Work(runLoop: runLoop, modes: modes.map(\.rawValue) as CFArray, body: body)
    }

    /// Work that runs on one thread's run loop, wherever it's sent from.
    ///
    /// It's `@unchecked Sendable` because it carries `body` across threads without ever running it there: `perform()`
    /// only queues it on the run loop, through CFRunLoop's functions that are safe from any thread, and the body runs
    /// on the run loop's own thread, where what it touches lives.
    struct Work: @unchecked Sendable {
        let runLoop: CFRunLoop
        let modes: CFArray
        let body: () -> Void

        /// Runs `body` on the run loop's thread, the next time its run loop turns in one of the modes.
        func perform() {
            CFRunLoopPerformBlock(runLoop, modes, body)
            CFRunLoopWakeUp(runLoop)
        }
    }
}
