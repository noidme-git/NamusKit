import Foundation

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
        let backoff = retryPolicy.reconnectDelay(afterFailures: failures, randomUnit: randomUnit)
        guard case .handshakeRejected(_, let asked?) = error else {
            return backoff
        }
        guard asked <= retryPolicy.maximumRetryAfter else {
            return nil
        }
        return max(asked, backoff)
    }

    /// Whether another attempt might get past `error`.
    func isWorthRetrying(_ error: RealtimeError) -> Bool {
        switch error {
        case .handshakeRejected(let statusCode, _):
            retryPolicy.retryableStatusCodes.contains(statusCode)
        case .closedByServer(let code, _):
            !finalCloseCodes.contains(code)
        case .connectionFailed(let code):
            !Self.lastingConnectionFailures.contains(code)
        case .invalidURL, .authenticationRejected, .stopped:
            false
        case .routeUnavailable, .messageTooLarge, .timedOut, .authenticationFailed, .queueFull, .cancelled:
            true
        }
    }

    /// How long an attempt may take to open its socket, after `failures` attempts in a row failed: the open timeout,
    /// doubled for each failure up to four times it, so that a slow network gets through in the end.
    func openTimeout(afterFailures failures: Int) -> Duration {
        openTimeout * (1 << min(max(0, failures), 2))
    }

    /// Connection failures that another attempt would meet again.
    private static let lastingConnectionFailures: Set<URLError.Code> = [
        .badURL, .unsupportedURL, .appTransportSecurityRequiresSecureConnection
    ]
}
