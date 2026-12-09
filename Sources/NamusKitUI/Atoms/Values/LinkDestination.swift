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
/// - A host that spells an IPv4 address in a browser's shorthand, such as `0x7f.1`, `0177.0.0.1` or `2130706433`,
///   reads as the dotted quad the browser reaches, `127.0.0.1`.
/// - A user name before an "@" is never mistaken for the host: `https://bank.example@other.example` goes to
///   `other.example`, and ``hasUserInfo`` says to warn about it.
/// - The ``displayString`` leaves the user name out, keeps every other part of the address percent-encoded, as plain
///   ASCII that no right-to-left mark can reorder, and stops at 200 characters, never inside an escape.
///
/// A host that couldn't be reached as written, with a slash, a space or a control character in it, characters that
/// have no ASCII form, or a last label that's a number when the whole spells no IPv4 address, gives nil. The value is
/// pure: it reads the URL and fetches nothing.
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
    /// alphabets, an IPv4 address as its dotted quad however it was written, and an IPv6 address without its brackets.
    public let host: String
    /// Whether the host has a label in its "xn--" form: written, or meant to be read, in another alphabet, where
    /// letters that look alike can pass for a familiar host.
    public let hasPunycodeHost: Bool
    /// Whether the link names a user, or a user and a password, before an "@", which can make another host appear to
    /// be the destination.
    public let hasUserInfo: Bool
    /// The link to show in full: its scheme, host, port, path, query and fragment, without the user name, in plain
    /// ASCII, and at most 200 characters, ending in "…" when cut, with no escape cut in two.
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
        self.displayString = Self.displayed(shown)
    }

    /// `host` as a browser reaches it, in lower case and in ASCII, or nil when no browser could: an IPv6 address
    /// without its brackets, a domain as ``asciiDomain(_:)`` gives it, and a domain whose last label is a number as
    /// the IPv4 address it spells. A domain needs a name between each pair of dots; one dot may end it.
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
              !host.unicodeScalars.contains(where: isForbiddenInDomain),
              let domain = asciiDomain(host)
        else { return nil }
        return endsInNumber(domain) ? ipv4Address(domain) : domain
    }

    /// `host` in lower case and in ASCII: as it is when it's in ASCII already, and otherwise in the "xn--" form
    /// Foundation's IDNA mapping gives it; nil when it has no ASCII form.
    private static func asciiDomain(_ host: Substring) -> String? {
        if host.unicodeScalars.allSatisfy(\.isASCII) {
            return host.lowercased()
        }
        var components = URLComponents()
        components.host = String(host)
        guard let ascii = components.url?.host(percentEncoded: false), ascii.unicodeScalars.allSatisfy(\.isASCII)
        else { return nil }
        return ascii.lowercased()
    }

    /// Whether a browser reads `domain`, in lower case and ASCII, as an IPv4 address: its last label, after any one
    /// dot that ends it, is decimal digits, or "0x" and hexadecimal digits, as the WHATWG URL standard's "ends in a
    /// number" says.
    private static func endsInNumber(_ domain: String) -> Bool {
        var labels = domain.split(separator: ".", omittingEmptySubsequences: false)
        if labels.count > 1, labels.last?.isEmpty == true {
            labels.removeLast()
        }
        guard let last = labels.last, !last.isEmpty else { return false }
        if last.hasPrefix("0x") {
            return last.dropFirst(2).unicodeScalars.allSatisfy(\.properties.isASCIIHexDigit)
        }
        return last.unicodeScalars.allSatisfy { ("0"..."9").contains($0) }
    }

    /// The dotted quad of the IPv4 address `domain` spells, as the WHATWG URL standard's IPv4 parser reads it, or nil
    /// when it spells none: one to four parts, each decimal, octal after a "0" or hexadecimal after "0x", every part
    /// but the last at most 255, and the last filling the bytes that remain.
    private static func ipv4Address(_ domain: String) -> String? {
        var parts = domain.split(separator: ".", omittingEmptySubsequences: false)
        if parts.count > 1, parts.last?.isEmpty == true {
            parts.removeLast()
        }
        guard parts.count <= 4 else { return nil }
        var numbers: [UInt64] = []
        for part in parts {
            guard let number = ipv4Number(part) else { return nil }
            numbers.append(number)
        }
        guard let last = numbers.popLast(), numbers.allSatisfy({ $0 <= 255 }), last < 1 << (8 * (4 - numbers.count))
        else { return nil }
        let address = numbers.enumerated().reduce(last) { address, part in
            address + part.element << (8 * (3 - part.offset))
        }
        return (0..<4).map { String(address >> (8 * (3 - $0)) & 255) }.joined(separator: ".")
    }

    /// One part of an IPv4 host: hexadecimal after "0x", octal after a "0", decimal otherwise, and 0 for a bare "0x";
    /// nil when it isn't a number in its base, or is more than any address can hold.
    private static func ipv4Number(_ part: Substring) -> UInt64? {
        guard !part.isEmpty else { return nil }
        var digits = part
        var radix: UInt64 = 10
        if digits.count >= 2, digits.hasPrefix("0x") {
            digits = digits.dropFirst(2)
            radix = 16
        } else if digits.count >= 2, digits.hasPrefix("0") {
            digits = digits.dropFirst()
            radix = 8
        }
        var number: UInt64 = 0
        for character in digits {
            guard character.isASCII, let digit = character.hexDigitValue.map({ UInt64($0) }), digit < radix else {
                return nil
            }
            number = number * radix + digit
            guard number <= UInt64(UInt32.max) else { return nil }
        }
        return number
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

    /// `text` as ``displayString`` shows it: every character outside printable ASCII percent-encoded, so nothing in it
    /// can reorder or hide what's around it, and cut to ``displayLimit`` characters, ending in "…" when it was longer.
    ///
    /// The encoding stops once the text is past the limit, so a long link costs no more than a short one, and the cut
    /// backs off to before an escape it would split, so the text never ends in part of one.
    private static func displayed(_ text: String) -> String {
        var plain: [UInt8] = []
        plain.reserveCapacity(displayLimit + 12) // The limit, and one more character's escapes.
        for scalar in text.unicodeScalars {
            guard plain.count <= displayLimit else { break }
            if (0x21...0x7E).contains(scalar.value) {
                plain.append(UInt8(scalar.value))
            } else {
                for byte in scalar.utf8 {
                    plain += [UInt8(ascii: "%"), hexDigits[Int(byte >> 4)], hexDigits[Int(byte & 0x0F)]]
                }
            }
        }
        guard plain.count > displayLimit else { return String(decoding: plain, as: UTF8.self) }
        var kept = plain.prefix(displayLimit - 1)
        if let escape = kept.suffix(2).lastIndex(of: UInt8(ascii: "%")) {
            kept = kept[..<escape]
        }
        return String(decoding: kept, as: UTF8.self) + "…"
    }

    /// The digits of a percent-escape, in upper case.
    private static let hexDigits = Array("0123456789ABCDEF".utf8)
}
