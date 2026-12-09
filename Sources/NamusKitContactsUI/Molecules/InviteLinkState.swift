import Foundation

/// Where one of the person's own invites stands: not made yet, ready to share, or expired.
///
/// ```swift
/// switch invites.link {
/// case .notMade: Button("Make a link") { try? invites.makeLink() }
/// case .ready(let link): ShareLink(item: link.url)
/// case .expired: Button("Make a new link") { try? invites.makeLink() }
/// }
/// ```
public enum InviteLinkState: Sendable, Hashable {
    /// No invite is made yet, or the last one was put away.
    case notMade
    /// The invite works until its expiration date.
    case ready(InviteLink)
    /// The invite's expiration date has passed: it no longer adds anyone.
    case expired(InviteLink)

    /// The invite, ready or expired; nil when none is made.
    public var link: InviteLink? {
        switch self {
        case .notMade: nil
        case .ready(let link), .expired(let link): link
        }
    }

    /// Whether there's an invite that still works.
    public var isReady: Bool {
        if case .ready = self { true } else { false }
    }

    /// How long the invite has left at `date`: zero once it has expired, and when none is made.
    public func timeRemaining(at date: Date) -> Duration {
        guard case .ready(let link) = self else { return .zero }
        return max(Duration.time(until: link.expirationDate, from: date), .zero)
    }

    /// The state at `date`: a ready invite whose expiration date has come is expired.
    public func updated(at date: Date) -> InviteLinkState {
        guard case .ready(let link) = self, link.invite.isExpired(at: date) else { return self }
        return .expired(link)
    }
}
