import Foundation
import NamusKitAPI
import Synchronization

/// Opens sockets with `URLSessionWebSocketTask`, on a network route of the app's choosing.
///
/// Each socket asks the route for a session as it opens, so a change of route, such as a private route becoming
/// ready, applies to the next socket. The opening handshake is done once the server switches to WebSocket and answers
/// a first ping.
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

    /// Creates a connector.
    ///
    /// - Parameters:
    ///   - route: The route sockets take; by default a ``NamusKitAPI/DirectRoute`` of the connector's own.
    ///   - maximumMessageSize: The largest message a socket takes from the server, in bytes; 1 MiB by default. A larger
    ///     one ends the socket with ``RealtimeError/messageTooLarge``, so a server can't make the app buffer without
    ///     bound.
    public init(route: some NetworkRoute = DirectRoute(), maximumMessageSize: Int = 1_048_576) {
        self.route = route
        self.maximumMessageSize = max(1, maximumMessageSize)
    }

    /// Opens a socket for `request`, and returns it once the server has switched to WebSocket and answered a ping.
    ///
    /// - Parameter request: The opening handshake's request: a `ws` or `wss` URL, and any headers.
    /// - Throws: ``RealtimeError/invalidURL`` for a URL that isn't `ws` or `wss`, ``RealtimeError/routeUnavailable``
    ///   when the route can't carry sockets now, or how the handshake failed.
    public func connect(_ request: URLRequest) async throws(RealtimeError) -> any WebSocket {
        guard let url = request.url, let scheme = url.scheme?.lowercased(), scheme == "ws" || scheme == "wss",
              let host = url.host(), !host.isEmpty else {
            throw .invalidURL
        }
        let session: URLSession
        do {
            session = try await route.session(for: request)
        } catch .cancelled {
            throw .cancelled
        } catch {
            throw .routeUnavailable
        }
        let socket = URLSessionWebSocket(
            task: session.webSocketTask(with: request),
            maximumMessageSize: maximumMessageSize
        )
        try await socket.open()
        return socket
    }
}

/// A socket on a `URLSessionWebSocketTask`.
final class URLSessionWebSocket: WebSocket {
    /// What the socket has received and who waits for it. The task takes one receive at a time, and a receive it
    /// completes for a caller that has stopped waiting goes to the next caller, so cancelling a receive loses nothing.
    private struct Reception {
        /// Whether the task has a receive outstanding.
        var isReceiving = false
        /// What came for callers that had stopped waiting, oldest first.
        var unclaimed: [Result<SocketMessage, RealtimeError>] = []
        var receivers: [CompletionSlot<SocketMessage>] = []
    }

    private let task: URLSessionWebSocketTask
    /// Whether this side closed the socket, so that what fails after is a cancellation, not a failure.
    private let isClosed = Mutex(false)
    private let reception = Mutex(Reception())

    init(task: URLSessionWebSocketTask, maximumMessageSize: Int) {
        task.maximumMessageSize = maximumMessageSize
        self.task = task
    }

    /// Starts the task, and returns once the handshake is done: when the task says it opened, or a first ping comes
    /// back, whichever is first.
    func open() async throws(RealtimeError) {
        let opening = CompletionSlot<Void>()
        task.delegate = OpeningDelegate(
            opened: { opening.resolve(.success(())) },
            failed: { [self] error in opening.resolve(.failure(failure(from: error))) }
        )
        task.resume()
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
        let receiver = CompletionSlot<SocketMessage>()
        let (ready, startsReceiving): (Result<SocketMessage, RealtimeError>?, Bool) = reception.withLock { reception in
            if !reception.unclaimed.isEmpty {
                return (Optional(reception.unclaimed.removeFirst()), false)
            }
            reception.receivers.append(receiver)
            defer { reception.isReceiving = true }
            return (nil, !reception.isReceiving)
        }
        if let ready {
            return try ready.get()
        }
        if startsReceiving {
            receiveNext()
        }
        return try await receiver.value()
    }

    /// Takes the next message from the task for the first caller still waiting, and goes on while callers wait.
    private func receiveNext() {
        task.receive { [self] result in
            let outcome: Result<SocketMessage, RealtimeError> = switch result {
            case .success(.string(let text)): .success(.text(text))
            case .success(.data(let data)): .success(.binary(data))
            case .success: .failure(.connectionFailed(.cannotParseResponse))
            case .failure(let error): .failure(failure(from: error))
            }
            let goesOn = reception.withLock { reception in
                var isClaimed = false
                while !isClaimed, !reception.receivers.isEmpty {
                    isClaimed = reception.receivers.removeFirst().resolve(outcome)
                }
                if !isClaimed {
                    reception.unclaimed.append(outcome)
                }
                reception.receivers.removeAll { $0.isOpen == false }
                reception.isReceiving = !reception.receivers.isEmpty
                return reception.isReceiving
            }
            if goesOn {
                receiveNext()
            }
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
            task.cancel(with: .normalClosure, reason: nil)
        }
    }

    /// What a failed call means, read from the task: the status that refused the handshake, the code the server
    /// closed with, or the transfer error.
    private func failure(from error: any Error) -> RealtimeError {
        if isClosed.withLock({ $0 }) {
            return .cancelled
        }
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

/// Hears from a socket's task while it opens, and keeps it from following redirects.
private final class OpeningDelegate: NSObject, URLSessionWebSocketDelegate, Sendable {
    private let opened: @Sendable () -> Void
    private let failed: @Sendable (any Error) -> Void

    init(opened: @escaping @Sendable () -> Void, failed: @escaping @Sendable (any Error) -> Void) {
        self.opened = opened
        self.failed = failed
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
        nil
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
