import SwiftUI

/// The kit's words for a range of values: "₹1,000 – ₹5,000", two values with the dash a range takes between them, as
/// a range slider shows its values, a price label a range of prices, and a filter's chip or token its chosen range;
/// and "From 2015 to 2024", what VoiceOver hears of a range. Each is declared here once, so it keeps one entry in the
/// kit's catalogue.
extension KitWords {
    /// "₹1,000 – ₹5,000": two values with the dash a range takes between them, `lower` first, as a range slider shows
    /// its values, a price label a range of prices, and a filter's chip or token its chosen range.
    static func range(_ lower: Text, _ upper: Text) -> Text {
        Text(
            "\(lower) – \(upper)",
            bundle: #bundle,
            comment: """
                Two values with a dash between them, lower first: a range slider's values over its track, such as \
                ₹1,000 – ₹5,000; a price label's range of prices before a size or colour is chosen, such as \
                ₹499 – ₹899; and a filter's chosen range on its chip or token, such as 500 – 2,000.
                """
        )
    }

    /// "From 2015 to 2024": what VoiceOver hears of a range, `lower` first, each end written in its own style, as a
    /// range of prices reads each price with its currency's name, "From 499 Indian rupees to 899 Indian rupees". The
    /// words are the kit's, read in the reader's locale, and each end is written in that locale too.
    static func spokenRange<Lower: FormatStyle & Sendable, Upper: FormatStyle & Sendable>(
        _ lower: Lower.FormatInput,
        format lowerFormat: Lower,
        _ upper: Upper.FormatInput,
        format upperFormat: Upper
    ) -> LocalizedStringResource
    where Lower.FormatInput: Sendable, Lower.FormatOutput == String,
        Upper.FormatInput: Sendable, Upper.FormatOutput == String {
        LocalizedStringResource(
            "From \(lower, format: lowerFormat) to \(upper, format: upperFormat)",
            bundle: #bundle,
            comment: """
                VoiceOver's reading of a range, lowest first: a range of prices, such as a product's before its size \
                or colour is chosen, From 499 rupees to 899 rupees; and a filter's chosen range, such as From 2015 \
                to 2024.
                """
        )
    }
}
