import Foundation

/// An internet identifier for a Nostr key (NIP-05): a name at a domain, such as `harbour@example.com`, which the
/// domain's `nostr.json` maps to a key. ``NostrAddressResolver`` looks it up.
///
/// A name holds only `a-z`, `0-9`, `-`, `_` and `.`, read lowercased, since NIP-05 names don't tell cases apart. The
/// domain is a host name in lowercase ASCII, at least two labels long. The name `_` stands for the domain itself:
/// `_@example.com` shows as `example.com`, and `example.com` alone reads as `_@example.com`.
public struct NostrAddress: Sendable, Hashable, CustomStringConvertible {
    /// The name, lowercased, such as `harbour`, or `_` for the domain itself.
    public let name: String

    /// The domain whose `nostr.json` lists the name, lowercased, such as `example.com`.
    public let domain: String

    /// Reads an address from `name@domain`, or from a domain alone, as `_@domain`. Spaces and line breaks around it
    /// are ignored.
    ///
    /// - Parameter text: The address as a person typed or pasted it.
    /// - Returns: `nil` when it isn't an address: an empty name, a character NIP-05 doesn't allow in a name, or a
    ///   domain that isn't a host name, with a port or a path, or with letters beyond ASCII.
    public init?(_ text: String) {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .split(separator: "@", omittingEmptySubsequences: false)
        let name: Substring
        let domain: Substring
        switch parts.count {
        case 1:
            (name, domain) = ("_", parts[0])
        case 2:
            (name, domain) = (parts[0], parts[1])
        default:
            return nil
        }
        guard Self.isName(name), Self.isDomain(domain) else { return nil }
        self.name = String(name)
        self.domain = String(domain)
    }

    /// The address as it's shown: `name@domain`, or the domain alone for its own name `_`.
    public var description: String {
        name == "_" ? domain : "\(name)@\(domain)"
    }

    /// Whether `name` is one or more of the characters NIP-05 allows in a name.
    private static func isName(_ name: Substring) -> Bool {
        !name.isEmpty && name.unicodeScalars.allSatisfy { scalar in
            ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) || "-_.".unicodeScalars.contains(scalar)
        }
    }

    /// Whether `domain` is a host name: two or more labels of `a-z`, `0-9` and `-`, each 1 to 63 long and neither
    /// starting nor ending with `-`, 253 characters in all at most.
    private static func isDomain(_ domain: Substring) -> Bool {
        let labels = domain.split(separator: ".", omittingEmptySubsequences: false)
        return domain.count <= 253 && labels.count >= 2 && labels.allSatisfy { label in
            (1...63).contains(label.count) && label.first != "-" && label.last != "-"
                && label.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "-" }
        }
    }
}
