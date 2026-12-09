import Foundation
import NamusKitContacts

/// An invite and the link that carries it: what a person shares to be added, as a link or as a QR code of it.
///
/// ```swift
/// ShareLink(item: link.url)
/// Text(link.expirationDate, style: .relative)
/// ```
public struct InviteLink: Sendable, Hashable, Identifiable {
    /// The signed invite.
    public let invite: Invite
    /// The link that carries it, in the app's ``NamusKitContacts/InviteLinkFormat``: to share, or to show as a QR
    /// code.
    public let url: URL

    /// The invite's identifier.
    public var id: UUID {
        invite.id
    }

    /// When the invite stops working.
    public var expirationDate: Date {
        invite.expirationDate
    }

    /// Creates the link of `invite` in `format`.
    ///
    /// - Parameters:
    ///   - invite: The signed invite.
    ///   - format: How the app's invite links look.
    public init(_ invite: Invite, format: InviteLinkFormat) {
        self.invite = invite
        url = format.encode(invite)
    }
}
