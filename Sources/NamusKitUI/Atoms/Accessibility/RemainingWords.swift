import Foundation

/// The kit's words for how many of something limited are left: uses of a button that counts them, or an allowance the
/// app gives, such as likes or contacts a person may view. Declared here once, so every view that says it shares one
/// comment to translators and one form for each count.
enum RemainingWords {
    /// "3 left": how many are left, in the form the language gives that number; below zero reads as none.
    static func left(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(max(count, 0)) left",
            bundle: #bundle,
            comment: """
                How many of something limited are left, such as 3 left: VoiceOver's value for a button under a card \
                people swipe through, such as Highlight, that people can use a limited number of times; and the words \
                beside an allowance, such as likes or contacts a person may view. The one form is for a single one.
                """
        )
    }

    /// "3 of 5 left": how many are left of an allowance that renews at a total.
    static func left(_ count: Int, of total: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(max(count, 0)) of \(max(total, 0)) left",
            bundle: #bundle,
            comment: """
                How much of an allowance is left, such as 3 of 5 left: likes, contacts a person may view, or boosts, \
                which renew to the second number. Shown beside a bar and read by VoiceOver. Translators may put the \
                numbers in the order the language reads them.
                """
        )
    }
}
