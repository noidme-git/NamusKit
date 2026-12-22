import Foundation
import NamusKitAPI
import NamusKitCore
import Synchronization

/// Opens sockets with `URLSessionWebSocketTask`, on a network route of the app's choosing.
///
/// Each socket asks the route for a session as it opens, so a change of route, such as a private route becoming
/// ready, applies to the next socket, and the route's changes reach the connection through ``networkRouteChanges()``,
/// so a socket that took the old route closes. The opening handshake is done once the server switches to WebSocket
/// and answers a first ping.
///
/// A socket doesn't follow redirects: a server that answers the handshake with one fails it with
/// ``RealtimeError/handshakeRejected(statusCode:retryAfter:)``, so credentials never go to another server.
///
/// ```swift
/// let connector = URLSessionWebSocketConnector(route: DirectRoute(), maximumMessageSize: 512 * 1024)
/// let connection = WebSocketConnection(request: URLRequest(url: url), connector: connector)
/// ```
public struct URLSessionWebSocketConnector: WebSocketConnector {
    private let route: any NetworkRoute
    private let maximumMessageSize: Int
    private let log: Log

    /// Creates a connector.
    ///
    /// - Parameters:
    ///   - route: The route sockets take; by default a ``NamusKitAPI/DirectRoute`` of the connector's own.
    ///   - maximumMessageSize: The largest message a socket takes from the server, in bytes; 1 MiB by default. A larger
    ///     one ends the socket with ``RealtimeError/messageTooLarge``, so a server can't make the app buffer without
    ///     bound.
    ///   - log: Where the connector logs, under "realtime.connector", requests it refuses, routes that can't carry
    ///     a socket, redirects it doesn't follow and sockets it closes: never a URL or a header.
    public init(route: some NetworkRoute = DirectRoute(), maximumMessageSize: Int = 1_048_576, log: Log = .disabled) {
        self.route = route
        self.maximumMessageSize = max(1, maximumMessageSize)
        var log = log
        log.category = "realtime.connector"
        self.log = log
    }

    /// Opens a socket for `request`, and returns it once the server has switched to WebSocket and answered a ping.
    ///
    /// - Parameter request: The opening handshake's request: a `ws` or `wss` URL, and any headers.
    /// - Throws: ``RealtimeError/invalidURL`` for a URL that isn't `ws` or `wss`, ``RealtimeError/routeUnavailable``
    ///   when the route can't carry sockets now, or how the handshake failed.
    public func connect(_ request: URLRequest) async throws(RealtimeError) -> any WebSocket {
        guard let url = request.url, let scheme = url.scheme?.lowercased(), scheme == "ws" || scheme == "wss",
              let host = url.host(), !host.isEmpty else {
            log.error("Refused to open a socket for a URL that isn't an absolute ws or wss URL")
            throw .invalidURL
        }
        let session: URLSession
        do {
            session = try await route.session(for: request)
        } catch .cancelled {
            throw .cancelled
        } catch {
            log.debug("The route can't carry a socket now: \(error)")
            throw .routeUnavailable
        }
        let task = session.webSocketTask(with: request)
        task.maximumMessageSize = maximumMessageSize
        let socket = URLSessionWebSocket(task: task, log: log)
        try await socket.open()
        return socket
    }

    /// The route's changes: a signal each time a socket it carries must leave the way it took.
    public func networkRouteChanges() -> AsyncStream<Void> {
        route.changes()
    }
}

/// A socket on a `URLSessionWebSocketTask`, or in tests on a scripted ``SocketTask``.
final class URLSessionWebSocket: WebSocket {
    private let task: any SocketTask
    /// Whether this side closed the socket, so that what fails after is a cancellation, not a failure.
    private let isClosed = Mutex(false)
    /// Keeps a message the task received for a receive that was cancelled meanwhile, for the next one.
    private let reception: ReceiveBuffer
    private let log: Log

    /// Wraps `task`, which the socket starts when it opens.
    ///
    /// - Parameter log: Where the socket logs, under the connector's category, "realtime.connector": the redirects
    ///   it doesn't follow, and its closing.
    init(task: some SocketTask, log: Log = .disabled) {
        self.task = task
        var log = log
        log.category = "realtime.connector"
        self.log = log
        reception = ReceiveBuffer { completion in
            task.receive { result in
                let outcome: Result<SocketMessage, RealtimeError> = switch result {
                case .success(.string(let text)): .success(.text(text))
                case .success(.data(let data)): .success(.binary(data))
                case .success: .failure(.connectionFailed(.cannotParseResponse))
                case .failure(let error): .failure(Self.failure(from: error, on: task))
                }
                completion(outcome)
            }
        }
    }

    /// Starts the task, and returns once the handshake is done: when the task says it opened, or a first ping comes
    /// back, whichever is first.
    func open() async throws(RealtimeError) {
        let opening = CompletionSlot<Void>()
        task.start(
            opened: { opening.resolve(.success(())) },
            failed: { [self] error in opening.resolve(.failure(failure(from: error))) },
            log: log
        )
        task.sendPing { [self] error in
            opening.resolve(error.map { .failure(failure(from: $0)) } ?? .success(()))
        }
        do {
            try await opening.value()
        } catch {
            close()
            throw error
        }
    }

    func send(_ message: SocketMessage) async throws(RealtimeError) {
        let sending = CompletionSlot<Void>()
        let taskMessage: URLSessionWebSocketTask.Message = switch message {
        case .text(let text): .string(text)
        case .binary(let data): .data(data)
        }
        task.send(taskMessage) { [self] error in
            sending.resolve(error.map { .failure(failure(from: $0)) } ?? .success(()))
        }
        try await sending.value()
    }

    func receive() async throws(RealtimeError) -> SocketMessage {
        do {
            return try await reception.receive()
        } catch {
            throw isClosed.withLock { $0 } ? .cancelled : error
        }
    }

    func ping() async throws(RealtimeError) {
        let pinging = CompletionSlot<Void>()
        task.sendPing { [self] error in
            pinging.resolve(error.map { .failure(failure(from: $0)) } ?? .success(()))
        }
        try await pinging.value()
    }

    func close() {
        let wasClosed = isClosed.withLock { isClosed in
            defer { isClosed = true }
            return isClosed
        }
        if !wasClosed {
            log.debug("Closing the socket")
            task.cancel(with: .normalClosure, reason: nil)
        }
    }

    /// What a failed call means, read from the task: the status that refused the handshake, the code the server
    /// closed with, or the transfer error.
    private func failure(from error: any Error) -> RealtimeError {
        isClosed.withLock { $0 } ? .cancelled : Self.failure(from: error, on: task)
    }

    /// What a failed call on `task` means: the status that refused the handshake, the code the server closed with, or
    /// the transfer error.
    private static func failure(from error: any Error, on task: any SocketTask) -> RealtimeError {
        if let response = task.response as? HTTPURLResponse, response.statusCode != 101 {
            return .handshakeRejected(
                statusCode: response.statusCode,
                retryAfter: RetryAfter.delay(in: response, now: .now)
            )
        }
        if task.closeCode != .invalid {
            let reason = task.closeReason.flatMap { String(data: $0, encoding: .utf8) }
            return .closedByServer(code: task.closeCode.rawValue, reason: reason?.isEmpty == false ? reason : nil)
        }
        return RealtimeError(transferError: error)
    }
}

extension URLSessionWebSocketTask: SocketTask {
    /// Hears from the task through a delegate that follows no redirect, and resumes it.
    func start(opened: @escaping @Sendable () -> Void, failed: @escaping @Sendable (any Error) -> Void, log: Log) {
        delegate = OpeningDelegate(opened: opened, failed: failed, log: log)
        resume()
    }
}

/// Hears from a socket's task while it opens, and keeps it from following redirects.
final class OpeningDelegate: NSObject, URLSessionWebSocketDelegate, Sendable {
    private let opened: @Sendable () -> Void
    private let failed: @Sendable (any Error) -> Void
    private let log: Log

    init(
        opened: @escaping @Sendable () -> Void,
        failed: @escaping @Sendable (any Error) -> Void,
        log: Log
    ) {
        self.opened = opened
        self.failed = failed
        self.log = log
    }

    func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didOpenWithProtocol protocol: String?
    ) {
        opened()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        if let error {
            failed(error)
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        log.warning("Didn't follow a \(response.statusCode) redirect on a socket's handshake")
        return nil
    }
}

extension RealtimeError {
    /// The error for a failed transfer: a cancellation, a timeout, a message too large, or a failed connection.
    init(transferError error: any Error) {
        if error is CancellationError {
            self = .cancelled
            return
        }
        if let error = error as? URLError {
            switch error.code {
            case .cancelled: self = .cancelled
            case .timedOut: self = .timedOut
            default: self = .connectionFailed(error.code)
            }
            return
        }
        let error = error as NSError
        if error.domain == NSPOSIXErrorDomain {
            self = error.code == Int(EMSGSIZE) ? .messageTooLarge : .connectionFailed(.networkConnectionLost)
        } else {
            self = .connectionFailed(.unknown)
        }
    }
}

/// Reads the `Retry-After` header (RFC 9110, section 10.2.3): a number of seconds, or an HTTP date.
enum RetryAfter {
    /// The longest wait read from a header, about 31 years: any longer one means the same, too long to wait.
    private static let longestSeconds: Double = 1_000_000_000

    /// The wait `response` asks for, or `nil` when it has no `Retry-After` header that can be read.
    ///
    /// - Parameters:
    ///   - response: The answer to the opening handshake.
    ///   - now: The device's time, used only when an HTTP date comes without a `Date` header to measure it against.
    static func delay(in response: HTTPURLResponse, now: Date) -> Duration? {
        guard let value = response.value(forHTTPHeaderField: "Retry-After")?.trimmingCharacters(in: .whitespaces),
              !value.isEmpty else {
            return nil
        }
        if value.utf8.allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }) {
            guard let seconds = Double(value), seconds.isFinite else {
                return .seconds(longestSeconds)
            }
            return .seconds(min(seconds, longestSeconds))
        }
        let format = Date.HTTPFormatStyle()
        guard let date = try? format.parse(value) else {
            return nil
        }
        let serverNow = response.value(forHTTPHeaderField: "Date").flatMap { try? format.parse($0) } ?? now
        return .seconds(min(max(0, date.timeIntervalSince(serverNow)), longestSeconds))
    }
}
