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

    /// Whether `text` may be a value of type `string`, such as a person's message or a name from a server.
    ///
    /// Text keeps what writing needs and nothing that hides or reorders it:
    ///
    /// - The whitespace controls a person types or pastes stay: a tab, a line feed and a carriage return. Every other
    ///   C0 control, DEL and every C1 control is refused.
    /// - No bidi embedding, override or isolate, so text can't reorder what's drawn beside it. The left-to-right and
    ///   right-to-left marks stay: right-to-left text needs them.
    /// - No invisible text: no interlinear annotation (U+FFF9 to U+FFFB), which hides a run of text, no deprecated
    ///   format control (U+206A to U+206F), which changes how digits and joining are drawn, and no tag character
    ///   (U+E0000 to U+E007F), which carries ASCII nothing draws, except in the one place it's drawn: an emoji tag
    ///   sequence, a waving black flag followed by tags and a cancel tag, as in a subdivision's flag.
    /// - The joiners writing needs stay: the zero-width joiner of emoji and the zero-width non-joiner of Indic and
    ///   Persian scripts.
    ///
    /// How long it may be is the caller's to hold: content to the limits' ``Limits/contentStringLength``, state to its
    /// declaration.
    public static func isValidString(_ text: String) -> Bool {
        var isInFlagTags = false
        var previous: Unicode.Scalar?
        for scalar in text.unicodeScalars {
            if isTag(scalar) {
                // Tags follow the black flag, or another tag of its sequence, and the cancel tag ends the sequence.
                guard isInFlagTags || previous == blackFlag, scalar.value != 0xE0000, scalar.value != 0xE0001 else {
                    return false
                }
                isInFlagTags = scalar.value != cancelTag
            } else {
                if isInFlagTags { return false }
                if isRefusedInString(scalar) { return false }
            }
            previous = scalar
        }
        return !isInFlagTags
    }

    /// Whether `scalar` is refused anywhere in a string: a control other than tab, line feed and carriage return, a
    /// direction control, or a character that hides or restyles text.
    private static func isRefusedInString(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x09, 0x0A, 0x0D: false
        case 0x00...0x1F, 0x7F...0x9F: true
        case 0xFFF9...0xFFFB, 0x206A...0x206F: true
        default: isBidiControl(scalar)
        }
    }

    /// Whether `scalar` is a tag character, U+E0000 to U+E007F.
    private static func isTag(_ scalar: Unicode.Scalar) -> Bool { (0xE0000...0xE007F).contains(scalar.value) }

    /// The waving black flag, U+1F3F4, the one character tags may follow.
    private static let blackFlag: Unicode.Scalar = "\u{1F3F4}"
    /// The cancel tag, U+E007F, which ends an emoji tag sequence.
    private static let cancelTag: UInt32 = 0xE007F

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
