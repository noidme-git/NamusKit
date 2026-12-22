import Foundation
import NamusKitWire

/// How an app's invite links look: its scheme, host and path, with the invite in unpadded base64url after the `#`.
///
/// The invite rides in the fragment, which browsers never send to servers. Scripts on the page an `https` link opens
/// can still read it, and an invite is a pass anyone holding it can use, so a web page at the links' address must load
/// no script from anyone else, such as analytics or ads. Use the app's own scheme, or an `https` universal link:
///
/// ```swift
/// let links = InviteLinkFormat(scheme: "https", host: "example.com", path: "/invite")
/// let url = links.encode(invite)            // https://example.com/invite#AQ…
/// let opened = try links.decode(url, at: .now) // signature and expiration date checked
/// ```
///
/// Decoding reads only the format's own links. The scheme and host match in any case, as URLs allow; the path must
/// match exactly, though an empty path and `/` count as one. A query is ignored, as apps that pass links on sometimes
/// add one, and the invite never depends on it.
public struct InviteLinkFormat: Sendable, Hashable {
    /// The links' scheme, such as `https` or the app's own, in lowercase.
    public let scheme: String

    /// The links' host, such as `example.com`, or `invite` under the app's own scheme, in lowercase.
    public let host: String

    /// The links' path, such as `/invite`, or empty.
    public let path: String

    /// The longest link ``decode(_:at:)`` reads, in bytes of UTF-8: room for the largest invite, and a limit for
    /// whatever else is pasted or scanned.
    static let maximumLinkLength = 4_096

    /// Creates the format of links with this scheme, host and path.
    ///
    /// - Parameters:
    ///   - scheme: The scheme, such as `https` or the app's own. Kept in lowercase.
    ///   - host: The host, such as `example.com` or `invite`. Kept in lowercase.
    ///   - path: The path: empty, or starting with `/`. Empty by default.
    public init(scheme: String, host: String, path: String = "") {
        precondition(path.isEmpty || path.hasPrefix("/"), "An invite link's path must be empty or start with /")
        self.scheme = scheme.lowercased()
        self.host = host.lowercased()
        self.path = path
        precondition(!self.host.isEmpty && makeURL(fragment: "") != nil, "Not a scheme and host a URL can have")
    }

    /// The link that carries `invite`.
    public func encode(_ invite: Invite) -> URL {
        guard let url = makeURL(fragment: Base64URL.encode(invite.rawRepresentation)) else {
            preconditionFailure("A valid scheme, host and path with a base64url fragment always make a URL")
        }
        return url
    }

    /// The invite `url` carries, checked: its signature and its expiration date.
    ///
    /// - Parameters:
    ///   - url: A link opened, pasted or scanned.
    ///   - date: The time to check the expiration date against, by the app's clock.
    /// - Throws: ``ContactsError/notAnInviteLink`` if `url` isn't one of this format's links;
    ///   ``ContactsError/malformedInvite`` if the invite in it doesn't parse; ``ContactsError/unsupportedVersion`` if
    ///   a newer version of this kit made it; ``ContactsError/authenticationFailed`` if it was changed or its signature
    ///   isn't its inviter's; and ``ContactsError/expired`` if its expiration date has passed.
    public func decode(_ url: URL, at date: Date) throws(ContactsError) -> Invite {
        guard url.absoluteString.utf8.count <= Self.maximumLinkLength,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == scheme,
              components.host?.lowercased() == host,
              components.user == nil, components.password == nil, components.port == nil,
              Self.isRoot(path) ? Self.isRoot(components.path) : components.path == path,
              let fragment = components.percentEncodedFragment, !fragment.isEmpty else {
            throw .notAnInviteLink
        }
        let bytes: Data
        do {
            bytes = try Base64URL.decode(fragment)
        } catch {
            throw .malformedInvite
        }
        return try Invite(rawRepresentation: bytes, at: date)
    }

    /// The link with this format's scheme, host and path, and `fragment`.
    private func makeURL(fragment: String) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.path = path
        components.percentEncodedFragment = fragment
        return components.url
    }

    /// Whether `path` names the root: empty, or `/`.
    private static func isRoot(_ path: String) -> Bool {
        path.isEmpty || path == "/"
    }
}
