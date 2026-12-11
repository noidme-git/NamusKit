import SwiftUI

/// Words VoiceOver reads as one list, such as a row's title, its count and its share, or the parts of an address: each
/// part after the last with the language's comma, in the kit's own words, so a pause falls between them in every
/// language.
enum SpokenList {
    /// `parts` read in order, a comma between each and the next, as the reader's language writes it; nil for none.
    static func joined(_ parts: [Text]) -> Text? {
        guard var words = parts.first else { return nil }
        for part in parts.dropFirst() {
            words = Text(
                "\(words), \(part)",
                bundle: #bundle,
                comment: """
                    Two parts of what VoiceOver reads of one element, with a pause between them: a row's count, then \
                    its share, such as 812 ratings, 67 percent; one line of an address, then the next; or a country, \
                    then its calling code, such as India, +91.
                    """
            )
        }
        return words
    }

    /// `first` then `second`, read as one with the language's comma between them, in `locale`: for words the kit puts
    /// together as a string, such as a format style's. The same words as ``joined(_:)``.
    static func joined(_ first: String, _ second: String, in locale: Locale) -> String {
        var words = LocalizedStringResource(
            "\(first), \(second)",
            bundle: #bundle,
            comment: """
                Two parts of what VoiceOver reads of one element, with a pause between them: a row's count, then \
                its share, such as 812 ratings, 67 percent; one line of an address, then the next; or a country, \
                then its calling code, such as India, +91.
                """
        )
        words.locale = locale
        return String(localized: words)
    }
}
