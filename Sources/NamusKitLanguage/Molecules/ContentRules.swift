import Foundation

/// The rules a value written as text is held to: what a string, an identifier, a currency code and an image's address
/// may hold, and how a decimal, a moment and a length of time are written.
///
/// ``ContentDecoder`` holds content to them, and a renderer holds the values it keeps in state or passes on to the
/// same rules, so a value can't fit in one place and not in another:
///
/// ```swift
/// ContentRules.isValidString("Hello")                        // true
/// ContentRules.isValidString("Hel\u{202E}lo")                // false: a bidi override
/// ContentRules.duration(from: "PT1H30M")                     // 90 minutes
/// ContentRules.isValidImageAddress("https://img.example/a.jpg", hosts: ["img.example"])  // true
/// ```
///
/// Each rule fails closed: text that doesn't fit gives nil or false, never a guess. It's pure: what calls it logs what
/// it decides.
public enum ContentRules {
    /// The most UTF-8 bytes an image's address holds.
    static let imageAddressLength = 2_048

    // MARK: Strings

    /// Whether `text` may be a value of type `string`: no control character but a line feed, no DEL or C1 control,
    /// and no bidi embedding, override or isolate, so text can't reorder what's drawn beside it. The left-to-right and
    /// right-to-left marks stay: right-to-left text needs them.
    ///
    /// How long it may be is the caller's to hold: content to the limits' ``Limits/contentStringLength``, state to its
    /// declaration.
    public static func isValidString(_ text: String) -> Bool {
        !text.unicodeScalars.contains { scalar in
            (scalar.value < 0x20 && scalar != "\n") || (0x7F...0x9F).contains(scalar.value) || isBidiControl(scalar)
        }
    }

    /// Whether `text` may be a value of type `id`, such as a product's or a message's identifier: 1 to
    /// `maximumLength` Unicode scalars, with no control character, direction control or mark, and no whitespace.
    ///
    /// - Parameters:
    ///   - text: The identifier.
    ///   - maximumLength: The most Unicode scalars it may hold: the app's ``Limits/contentIdentifierLength``.
    public static func isValidIdentifier(
        _ text: String,
        maximumLength: Int = Limits.standard.contentIdentifierLength
    ) -> Bool {
        let length = text.unicodeScalars.count
        return length >= 1 && length <= maximumLength
            && !text.unicodeScalars.contains { TextScan.isForbidden($0) || $0.properties.isWhitespace }
    }

    /// Whether `code` is an ISO 4217 currency code, as a value of type `money` carries: three ASCII capitals.
    public static func isValidCurrencyCode(_ code: String) -> Bool {
        code.utf8.count == 3 && code.utf8.allSatisfy(ASCII.isUppercase)
    }

    /// Whether `address` may be the address of a value of type `image`: an `https` URL on one of `hosts`, in at most
    /// 2,048 bytes, with no user, password or port, and nothing a URL parser would strip or reinterpret.
    ///
    /// - Parameters:
    ///   - address: The image's address.
    ///   - hosts: The hosts the app's manifest lets images load from.
    public static func isValidImageAddress(_ address: String, hosts: Set<String>) -> Bool {
        guard address.utf8.count <= imageAddressLength, address.hasPrefix("https://"),
              !address.unicodeScalars.contains(where: { TextScan.isForbidden($0) || $0 == " " || $0 == "\\" }),
              let components = URLComponents(string: address),
              components.scheme == "https", components.user == nil, components.password == nil, components.port == nil,
              let host = components.host else { return false }
        return hosts.contains(host)
    }

    /// Whether `scalar` embeds, overrides or isolates a direction: U+202A to U+202E, and U+2066 to U+2069.
    static func isBidiControl(_ scalar: Unicode.Scalar) -> Bool {
        (0x202A...0x202E).contains(scalar.value) || (0x2066...0x2069).contains(scalar.value)
    }

    // MARK: Numbers and time

    /// The decimal `text` writes: an optional minus, then digits with at most one point, at most 18 digits in all and
    /// 8 after the point, and no leading zero, such as `499.00` or `-0.5`; nil for any other text.
    public static func decimal(from text: String) -> Decimal? {
        let bytes = Array(text.utf8)
        let unsigned = bytes.first == UInt8(ascii: "-") ? bytes.dropFirst() : bytes[...]
        let parts = unsigned.split(separator: UInt8(ascii: "."), omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(ASCII.isDigit) }) else {
            return nil
        }
        let whole = parts[0]
        let fraction = parts.count == 2 ? parts[1] : []
        guard whole.count + fraction.count <= 18, fraction.count <= 8,
              whole.count == 1 || whole.first != UInt8(ascii: "0") else { return nil }
        return Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    }

    /// The moment `text` names: RFC 3339 with an offset (`2026-12-11T09:30:00Z`, `2026-12-11T15:00:00+05:30`), with
    /// or without fractions of a second, in at most 40 bytes. Text without an offset names no moment, so it gives nil.
    public static func date(from text: String) -> Date? {
        DateText.date(from: text)
    }

    /// The length of time `text` writes, in the subset of ISO 8601 the language reads: `PnD` with up to 4 digits, or
    /// `PT` with hours, minutes and seconds in that order, each at most once (up to 4, 4 and 6 digits), such as `PT5M`
    /// or `PT1H30M`; nil for any other text.
    public static func duration(from text: String) -> Duration? {
        DurationText.duration(from: text)
    }
}
