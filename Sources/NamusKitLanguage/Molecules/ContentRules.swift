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
    /// - No bidi embedding, override or isolate, so text can't reorder what's drawn beside it.
    /// - No interlinear annotation (U+FFF9 to U+FFFB), which hides a run of text.
    /// - No invisible character (Unicode's default-ignorable code points, such as the zero-width space, the word
    ///   joiner, the byte order mark, the soft hyphen, the Hangul fillers and the tag characters), except the ones
    ///   writing needs, each kept beside a character that's drawn so no run of them can spell a hidden message:
    ///   - one variation selector right after a drawn character, as in an emoji's presentation or an ideograph's
    ///     variant;
    ///   - a zero-width joiner (emoji sequences), a zero-width non-joiner (Indic and Persian scripts), or a
    ///     left-to-right, right-to-left or Arabic letter mark (right-to-left text), at the start, after a drawn
    ///     character or after such a variation selector, never after another of them;
    ///   - the tags of a subdivision's flag Unicode recommends for general use (England, Scotland and Wales): a waving
    ///     black flag, the tags that name the subdivision, and a cancel tag. Any other run of tags draws as nothing.
    ///
    /// How long it may be is the caller's to hold: content to the limits' ``Limits/contentStringLength``, state to its
    /// declaration.
    public static func isValidString(_ text: String) -> Bool {
        var scalars = text.unicodeScalars.makeIterator()
        var previous = Previous.start
        while let scalar = scalars.next() {
            guard let next = previous.after(scalar),
                  scalar != blackFlag || takeSubdivisionTags(from: &scalars) else { return false }
            previous = next
        }
        return true
    }

    /// What the last scalar of a string was, for the invisible characters that may follow only certain ones.
    private enum Previous {
        /// Nothing yet: the string starts here.
        case start
        /// A character that's drawn, or whitespace.
        case drawn(isWhitespace: Bool)
        /// A variation selector, right after a drawn character.
        case variationSelector
        /// A joiner or a direction mark.
        case joinerOrMark

        /// What the last scalar is once `scalar` follows, or nil when `scalar` is refused here.
        func after(_ scalar: Unicode.Scalar) -> Previous? {
            let properties = scalar.properties
            if ContentRules.isRefusedInString(scalar) { return nil }
            if properties.isVariationSelector {
                guard case .drawn(isWhitespace: false) = self else { return nil }
                return .variationSelector
            }
            if ContentRules.joinersAndMarks.contains(scalar.value) {
                if case .joinerOrMark = self { return nil }
                return .joinerOrMark
            }
            if properties.isDefaultIgnorableCodePoint { return nil }
            return .drawn(isWhitespace: properties.isWhitespace)
        }
    }

    /// Takes from `scalars` the tags that follow a waving black flag and the cancel tag that ends them, when they name
    /// a subdivision whose flag Unicode recommends; false when they name anything else or don't end. A black flag
    /// with no tag after it is a flag of its own, and takes nothing.
    private static func takeSubdivisionTags(from scalars: inout String.UnicodeScalarView.Iterator) -> Bool {
        var lookahead = scalars
        guard var tag = lookahead.next(), isTag(tag) else { return true }
        var name = String.UnicodeScalarView()
        while tag.value != cancelTag {
            guard name.count < longestSubdivisionName, let following = lookahead.next(), isTag(following) else {
                return false
            }
            name.append(Unicode.Scalar(UInt8(tag.value - tagOffset)))
            tag = following
        }
        guard recommendedSubdivisionFlags.contains(String(name)) else { return false }
        scalars = lookahead
        return true
    }

    /// Whether `scalar` is refused wherever it sits: a control other than tab, line feed and carriage return, an
    /// interlinear annotation, or a direction control.
    private static func isRefusedInString(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x09, 0x0A, 0x0D: false
        case 0x00...0x1F, 0x7F...0x9F: true
        case 0xFFF9...0xFFFB: true
        default: isBidiControl(scalar)
        }
    }

    /// The invisible characters writing needs between drawn ones: the zero-width non-joiner and joiner, the
    /// left-to-right and right-to-left marks, and the Arabic letter mark.
    private static let joinersAndMarks: Set<UInt32> = [0x200C, 0x200D, 0x200E, 0x200F, 0x061C]

    /// The subdivisions whose flags Unicode recommends for general interchange: England, Scotland and Wales.
    private static let recommendedSubdivisionFlags: Set<String> = ["gbeng", "gbsct", "gbwls"]
    /// The most tags a subdivision's name takes: a region of up to three characters and a suffix of up to four.
    private static let longestSubdivisionName = 7

    /// Whether `scalar` is a tag character, U+E0000 to U+E007F.
    private static func isTag(_ scalar: Unicode.Scalar) -> Bool { (0xE0000...0xE007F).contains(scalar.value) }

    /// The waving black flag, U+1F3F4, the one character tags may follow.
    private static let blackFlag: Unicode.Scalar = "\u{1F3F4}"
    /// The cancel tag, U+E007F, which ends an emoji tag sequence.
    private static let cancelTag: UInt32 = 0xE007F
    /// How far a tag character sits above the ASCII character it names.
    private static let tagOffset: UInt32 = 0xE0000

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
    /// or without fractions of a second, in at most 40 bytes, from the first moment of the year 0000 to the last of
    /// 9999, UTC. Text without an offset names no moment, so it gives nil, as does a longer year or an offset that
    /// carries the moment past either end.
    public static func date(from text: String) -> Date? {
        DateText.date(from: text)
    }

    /// Whether `date`, a moment a value holds, is one ``date(from:)`` could name: from the first moment of the year
    /// 0000 to the last of 9999, UTC, to any fraction of a second.
    static func isValidDate(_ date: Date) -> Bool {
        DateText.moments.contains(date)
    }

    /// The length of time `text` writes, in the subset of ISO 8601 the language reads: `PnD` with up to 4 digits, or
    /// `PT` with hours, minutes and seconds in that order, each at most once (up to 4, 4 and 6 digits), such as `PT5M`
    /// or `PT1H30M`; nil for any other text.
    public static func duration(from text: String) -> Duration? {
        DurationText.duration(from: text)
    }

    /// Whether `duration`, a length of time a value holds, is one content holds: from none to 9,999 days, the longest
    /// ``duration(from:)`` reads, to any fraction of a second.
    static func isValidDuration(_ duration: Duration) -> Bool {
        DurationText.lengths.contains(duration)
    }
}
