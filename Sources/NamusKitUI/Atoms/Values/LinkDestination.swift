import Foundation

/// Where a link really goes, for the question asked before it opens and for the host a link's preview names.
///
/// Only web links make one: `http` and `https` with a host. Any other scheme, such as `tel`, `mailto`, `file` or
/// `javascript`, gives nil, so the link isn't opened from the kit's views.
///
/// The value names the host the browser would really reach, in the forms that can't be misread:
///
/// - The ``host`` is in lower case and in its ASCII form: a host written in other alphabets reads in its "xn--" form,
///   as browsers resolve it, so `аpple.com` written with a Cyrillic "а" shows as `xn--pple-43d.com`, and
///   ``hasPunycodeHost`` says to warn about it.
/// - A user name before an "@" is never mistaken for the host: `https://bank.example@other.example` goes to
///   `other.example`, and ``hasUserInfo`` says to warn about it.
/// - The ``displayString`` leaves the user name out, keeps every other part of the address percent-encoded, as plain
///   ASCII that no right-to-left mark can reorder, and stops at 200 characters.
///
/// A host that couldn't be reached as written, with a slash, a space or a control character in it, or characters
/// that have no ASCII form, gives nil. The value is pure: it reads the URL and fetches nothing.
///
/// ```swift
/// if let destination = LinkDestination(url: url) {
///     destination.host             // "other.example"
///     destination.hasUserInfo      // true for https://bank.example@other.example/login
///     destination.displayString    // "https://other.example/login"
/// }
/// ```
public struct LinkDestination: Sendable, Hashable {
    /// The link to open, as it was given.
    public let url: URL
    /// The host the link reaches, in lower case and in its ASCII form: "xn--" labels for a host written in other
    /// alphabets, and an IPv6 address without its brackets.
    public let host: String
    /// Whether the host has a label in its "xn--" form: written, or meant to be read, in another alphabet, where
    /// letters that look alike can pass for a familiar host.
    public let hasPunycodeHost: Bool
    /// Whether the link names a user, or a user and a password, before an "@", which can make another host appear to
    /// be the destination.
    public let hasUserInfo: Bool
    /// The link to show in full: its scheme, host, port, path, query and fragment, without the user name, in plain
    /// ASCII, and at most 200 characters, ending in "…" when cut.
    public let displayString: String

    /// The most characters ``displayString`` has.
    static let displayLimit = 200

    /// Reads where `url` goes, or gives nil when it isn't a web link with a host the browser could reach.
    ///
    /// - Parameter url: The link, as the app found it in text or a preview.
    public init?(url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host(percentEncoded: false).flatMap(Self.reachableHost)
        else { return nil }
        self.url = url
        self.host = host
        self.hasPunycodeHost = host.split(separator: ".").contains { $0.hasPrefix("xn--") }
        self.hasUserInfo = url.user(percentEncoded: true) != nil || url.password(percentEncoded: true) != nil

        var shown = "\(scheme)://\(host.contains(":") ? "[\(host)]" : host)"
        if let port = url.port {
            shown += ":\(port)"
        }
        shown += url.path(percentEncoded: true)
        if let query = url.query(percentEncoded: true) {
            shown += "?\(query)"
        }
        if let fragment = url.fragment(percentEncoded: true) {
            shown += "#\(fragment)"
        }
        self.displayString = Self.cut(Self.plainASCII(shown))
    }

    /// `host` as a browser reaches it, in lower case and in ASCII, or nil when no browser could: an IPv6 address
    /// without its brackets, a host in ASCII as it is, and a host in other alphabets in the "xn--" form Foundation's
    /// IDNA mapping gives it. A domain needs a name between each pair of dots; one dot may end it.
    private static func reachableHost(_ host: String) -> String? {
        var host = Substring(host)
        if host.hasPrefix("["), host.hasSuffix("]") {
            host = host.dropFirst().dropLast()
        }
        guard !host.isEmpty else { return nil }
        if host.contains(":") {
            return host.unicodeScalars.allSatisfy(isIPv6Scalar) ? host.lowercased() : nil
        }
        let name = host.hasSuffix(".") ? host.dropLast() : host
        guard !name.split(separator: ".", omittingEmptySubsequences: false).contains(where: \.isEmpty),
              !host.unicodeScalars.contains(where: isForbiddenInDomain)
        else { return nil }
        if host.unicodeScalars.allSatisfy(\.isASCII) {
            return host.lowercased()
        }
        var components = URLComponents()
        components.host = String(host)
        guard let ascii = components.url?.host(percentEncoded: false), ascii.unicodeScalars.allSatisfy(\.isASCII)
        else { return nil }
        return ascii.lowercased()
    }

    /// Whether `scalar` can be in an IPv6 address: a hexadecimal digit, a colon, or a dot of an IPv4 tail.
    private static func isIPv6Scalar(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isASCIIHexDigit || scalar == ":" || scalar == "."
    }

    /// Whether `scalar` can't be in a domain, as the WHATWG URL standard's forbidden domain code points: a control
    /// character, a space, or one of `#%/:<>?@[\]^|`.
    private static func isForbiddenInDomain(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value < 0x21 || scalar.value == 0x7F || "#%/:<>?@[\\]^|".unicodeScalars.contains(scalar)
    }

    /// `text` with every character outside printable ASCII percent-encoded, so nothing in it can reorder or hide what's
    /// around it.
    private static func plainASCII(_ text: String) -> String {
        var plain = ""
        for scalar in text.unicodeScalars {
            if (0x21...0x7E).contains(scalar.value) {
                plain.unicodeScalars.append(scalar)
            } else {
                for byte in String(scalar).utf8 {
                    plain += String(format: "%%%02X", byte)
                }
            }
        }
        return plain
    }

    /// `text` cut to ``displayLimit`` characters, ending in "…" when it was longer.
    private static func cut(_ text: String) -> String {
        guard text.count > displayLimit else { return text }
        return String(text.prefix(displayLimit - 1)) + "…"
    }
}
