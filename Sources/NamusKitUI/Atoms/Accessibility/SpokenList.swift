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
                    its share, such as 812 ratings, 67 percent; or one line of an address, then the next.
                    """
            )
        }
        return words
    }
}
