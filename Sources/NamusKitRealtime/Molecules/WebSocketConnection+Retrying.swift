import Foundation
import NamusKitCore

extension WebSocketConnection.Configuration {
    /// The wait before the next attempt, or `nil` when the connection should close instead.
    ///
    /// - Parameters:
    ///   - error: How the last attempt failed, or why the open socket dropped.
    ///   - failures: How many attempts in a row have failed, this one included.
    ///   - randomUnit: A random number from 0 up to 1, for the jitter.
    func retryDelay(after error: RealtimeError, failures: Int, randomUnit: Double) -> Duration? {
        guard isWorthRetrying(error), failures < max(1, retryPolicy.maximumAttempts) else {
            return nil
        }
        var policy = retryPolicy
        if case .closedByServer(let code, _) = error, Self.backOffCloseCodes.contains(code) {
            policy.backoff.jitter = 1
        }
        let backoff = policy.backoff.delay(afterFailures: failures, randomUnit: randomUnit)
        guard let asked = serverRequestedWait(after: error) else {
            return backoff
        }
        return max(asked, backoff)
    }

    /// The wait the server asked for with `Retry-After` after `error`, up to the policy's maximum; `nil` when it asked
    /// for none.
    func serverRequestedWait(after error: RealtimeError) -> Duration? {
        guard case .handshakeRejected(_, let asked?) = error else {
            return nil
        }
        return min(asked, max(.zero, retryPolicy.maximumRetryAfter))
    }

    /// Whether another attempt might get past `error`.
    func isWorthRetrying(_ error: RealtimeError) -> Bool {
        switch error {
        case .handshakeRejected(let statusCode, _):
            retryPolicy.retryableStatusCodes.contains(statusCode)
        case .closedByServer(let code, _):
            !nonRetryableCloseCodes.contains(code)
        case .connectionFailed(let code):
            !Self.lastingConnectionFailures.contains(code)
        case .invalidURL, .authenticationRejected, .stopped:
            false
        case .routeUnavailable, .messageTooLarge, .timedOut, .authenticationFailed, .queueFull, .cancelled:
            true
        }
    }

    /// How long an attempt may take to open its socket, after `failures` attempts in a row failed: the handshake
    /// timeout, doubled for each failure up to four times it, so that a slow network gets through in the end.
    func handshakeTimeout(afterFailures failures: Int) -> Duration {
        handshakeTimeout * (1 << min(max(0, failures), 2))
    }

    /// How long a check of the open socket may wait for its pong: a ping interval, or the handshake timeout when the
    /// connection doesn't ping.
    var socketCheckTimeout: Duration {
        pingInterval.flatMap { $0 > .zero ? $0 : nil } ?? handshakeTimeout
    }

    /// Close codes by which a server asks its clients to come back later: 1012 (Service Restart) and 1013 (Try Again
    /// Later).
    private static let backOffCloseCodes: Set<Int> = [1012, 1013]

    /// Connection failures that another attempt would meet again.
    private static let lastingConnectionFailures: Set<URLError.Code> = [
        .badURL, .unsupportedURL, .appTransportSecurityRequiresSecureConnection
    ]
}
