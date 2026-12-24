import Foundation

/// A country's calling code, such as +91 for India: what a phone number field shows before the number, with the
/// country's flag.
///
/// It holds the region and its code as the app knows them; the kit never looks a code up, so an app keeps its own list
/// of the regions it serves and the codes they dial.
///
/// ```swift
/// let india = CallingCode(region: Locale.Region("IN"), number: 91)
/// india.flag          // "🇮🇳"
/// ```
///
/// A calling code is never logged: with a number, it narrows down who someone is.
public struct CallingCode: Sendable, Hashable {
    /// The region the code dials, such as India, by its ISO 3166 code.
    public let region: Locale.Region
    /// The digits dialled for the region, without the "+", such as 91.
    public let number: Int

    /// Creates a calling code.
    ///
    /// - Parameters:
    ///   - region: The region the code dials.
    ///   - number: The digits dialled for it, without the "+".
    public init(region: Locale.Region, number: Int) {
        self.region = region
        self.number = number
    }

    /// The region's flag, as an emoji of its two letters, such as "🇮🇳"; nil for a region that isn't a country with two
    /// letters, such as "001", the world.
    public var flag: String? {
        let letters = region.identifier.uppercased().unicodeScalars
        guard letters.count == 2, letters.allSatisfy({ ("A"..."Z").contains($0) }) else { return nil }
        // The regional indicator symbols start at U+1F1E6, for "A".
        let symbols = letters.compactMap { Unicode.Scalar(0x1F1E6 + $0.value - 0x41) }
        return String(String.UnicodeScalarView(symbols))
    }

    /// The code as it's read, such as "+91", with its digits in `locale`'s numbering.
    func digits(in locale: Locale) -> String {
        "+" + number.formatted(.number.grouping(.never).locale(locale))
    }

    /// The code as it's drawn: ``digits(in:)`` inside a left-to-right isolate (U+2066 to U+2069), so the "+" leads the
    /// digits in a right-to-left layout too, never "91+", whatever surrounds it.
    package func shown(in locale: Locale) -> String {
        "\u{2066}" + digits(in: locale) + "\u{2069}"
    }
}

/// How a calling code reads to VoiceOver: the region's name, then the code, such as "India, +91", in the reader's
/// locale. A format style, so the words are kept as the code and resolve in whichever locale reads them.
struct CallingCodeSpokenStyle: FormatStyle {
    /// The locale the words are written in.
    var locale: Locale

    /// The style, in `locale`.
    init(locale: Locale = .autoupdatingCurrent) {
        self.locale = locale
    }

    /// "India, +91": the region's name in the locale, or its code where the locale has no name for it, then the code,
    /// joined as the locale joins the parts of what VoiceOver reads (``SpokenList``).
    func format(_ code: CallingCode) -> String {
        let name = locale.localizedString(forRegionCode: code.region.identifier) ?? code.region.identifier
        return SpokenList.joined(name, code.digits(in: locale), in: locale)
    }

    /// The style, writing in `locale`.
    func locale(_ locale: Locale) -> CallingCodeSpokenStyle {
        CallingCodeSpokenStyle(locale: locale)
    }
}
