import SwiftUI

/// The words a facet's choice reads in outside its facet, as a filter bar's quick chip or token shows it: the first
/// option chosen, in the facet's order, and how many more; a range's two ends, as its slider writes them, "500 –
/// 2,000", or, for money, in the locale's compact form with the symbol once, "₹1L – 3L"; or a least rating, after a
/// star, "★ 4 and up". VoiceOver hears the options as "Red, 1 more", the range as "From 500 to 2,000", each end in full
/// as its format reads it, such as "From 1,00,000 Indian rupees to 3,00,000 Indian rupees", and the rating as "4 and
/// up", skipping the star. A switch turned on has no words of its own: the facet's title says it.
///
/// One owner of how a choice is put into words beside its facet, so a chip and a token never say it two ways. Pure
/// value code: it writes nothing to the log.
struct FacetChoiceWords: Equatable {
    /// What shows: the first option chosen, the range, or the least rating.
    let shown: Text
    /// How many options are chosen past the one shown, which show after it as "+1"; 0 for any other kind.
    let more: Int
    /// The symbol before what shows, which VoiceOver skips: ``ratingSymbol`` before a least rating; none for any other
    /// kind.
    let symbol: String?
    /// What VoiceOver hears of the choice alone: "Red, 1 more", "From 500 to 2,000" or "4 and up".
    let spoken: ViewAccessibility.Words
    /// What it hears of the choice where its facet's title comes before it, as one text.
    private let spokenText: Text

    /// The words of `choice` in `facet`; nil where there are none: nothing chosen, a switch, options the facet no
    /// longer offers, or a choice of another kind than the facet.
    init?(_ choice: FilterSelection.Choice?, in facet: FilterFacet) {
        switch (facet.kind, choice) {
        case let (.options(options, _, _), .options(chosen)?):
            let titles = options.filter { chosen.contains($0.id) }.map(\.title)
            guard let first = titles.first else { return nil }
            let others = titles.count - 1
            let spokenText = others > 0 ? SpokenList.joined([first, Text(KitWords.more(others))]) ?? first : first
            self.init(shown: first, more: others, symbol: nil, spoken: .given(spokenText), spokenText: spokenText)
        case let (.range(_, _, format), .range(span)?):
            let style = NumberFormat.Style(format)
            let lower = FacetSectionLook.double(span.lowerBound)
            let upper = FacetSectionLook.double(span.upperBound)
            let words = KitWords.spokenRange(lower, format: style.spoken, upper, format: style.spoken)
            let shown = if case .currency(let code) = format {
                NumberFormat.compactRange(lower, upper, currencyCode: code)
            } else {
                KitWords.range(Text(lower, format: style), Text(upper, format: style))
            }
            self.init(shown: shown, more: 0, symbol: nil, spoken: .kit(words), spokenText: Text(words))
        case let (.minimumRating, .minimumRating(rating)?):
            let words = FacetSectionLook.andUpWords(rating)
            self.init(
                shown: Text(words),
                more: 0,
                symbol: Self.ratingSymbol,
                spoken: .kit(words),
                spokenText: Text(words)
            )
        default:
            return nil
        }
    }

    private init(shown: Text, more: Int, symbol: String?, spoken: ViewAccessibility.Words, spokenText: Text) {
        self.shown = shown
        self.more = more
        self.symbol = symbol
        self.spoken = spoken
        self.spokenText = spokenText
    }

    /// The symbol before a least rating's words: a filled star.
    static let ratingSymbol = "star.fill"

    /// What VoiceOver hears where the choice stands for its facet, as on a token: the facet's `title`, then the
    /// choice, "Price, From 500 to 2,000".
    func reading(after title: Text) -> ViewAccessibility.Words {
        .given(SpokenList.joined([title, spokenText]) ?? title)
    }
}
