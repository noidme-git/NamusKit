import Foundation

/// Why a relay accepted or refused an event, or closed a subscription: its message, and the machine-readable code
/// at its start (NIP-01), such as `rate-limited: slow down`.
///
/// Match on ``code`` to decide what to do; the ``message`` is the relay's own text, for diagnostics.
///
/// ```swift
/// if case .refused(let reason) = outcome, reason.code == .rateLimited {
///     scheduleRetry()
/// }
/// ```
public struct RelayReason: Sendable, Hashable {
    /// The machine-readable codes relays start their messages with (NIP-01).
    public enum Code: String, Sendable, Hashable, CaseIterable {
        /// The relay already has the event. It comes with an acceptance: the event is there.
        case duplicate
        /// The event lacks the proof of work the relay asks for (NIP-13).
        case proofOfWork = "pow"
        /// The relay refuses this author or client.
        case blocked
        /// Too many writes or subscriptions too fast: try again later, more slowly.
        case rateLimited = "rate-limited"
        /// The event or request breaks the protocol, such as an event dated too far in the future.
        case invalid
        /// The relay's policy doesn't allow this, whoever asks, such as a relay that only serves its members.
        case restricted
        /// The relay accepted the event but won't pass it on, as for an author it mutes.
        case muted = "mute"
        /// The relay failed.
        case error
        /// The relay wants credentials on this socket first (NIP-42). Its code is `auth-required`.
        case credentialRequired = "auth-required"
        /// The relay doesn't support what was asked of it.
        case unsupported
    }

    /// The relay's whole message, as it sent it. It's the relay's own text: show or log it only when the app trusts
    /// the relay to put nothing personal in it.
    public let message: String

    /// Creates a reason from a relay's message.
    public init(_ message: String) {
        self.message = message
    }

    /// The machine-readable code the message starts with, or `nil` when it starts with none this kit knows.
    public var code: Code? {
        guard let colon = message.firstIndex(of: ":") else { return nil }
        let prefix = message[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
        return Code(rawValue: prefix)
    }
}

extension RelayReason: CustomStringConvertible {
    /// The code alone, such as `rate-limited`, or `no code`: safe to log, unlike the relay's message.
    public var description: String {
        code?.rawValue ?? "no code"
    }
}
