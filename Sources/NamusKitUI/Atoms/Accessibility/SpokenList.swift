import SwiftUI

/// Words read as one list, by VoiceOver or on the screen, such as a row's title, its count and its share, the parts of
/// an address, or a person's name and age: each part after the last with the language's comma, in the kit's own words,
/// so a pause falls between them in every language, and the screen and VoiceOver say the same.
enum SpokenList {
    /// `parts` read in order, a comma between each and the next, as the reader's language writes it; nil for none.
    static func joined(_ parts: [Text]) -> Text? {
        guard var words = parts.first else { return nil }
        for part in parts.dropFirst() {
            words = Text(
                "\(words), \(part)",
                bundle: #bundle,
                comment: """
                    Two parts of one element, with a pause between them, as VoiceOver reads it or as the screen \
                    shows it: a row's count, then its share, such as 812 ratings, 67 percent; one line of an address, \
                    then the next; a country, then its calling code, such as India, +91; a person's name, then \
                    their age, such as Asha, 29, on their row or card; or a field's label, then the unit it takes, \
                    such as Asking price, Indian rupees.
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
                Two parts of one element, with a pause between them, as VoiceOver reads it or as the screen \
                shows it: a row's count, then its share, such as 812 ratings, 67 percent; one line of an address, \
                then the next; a country, then its calling code, such as India, +91; a person's name, then \
                their age, such as Asha, 29, on their row or card; or a field's label, then the unit it takes, \
                such as Asking price, Indian rupees.
                """
        )
        words.locale = locale
        return String(localized: words)
    }
}
