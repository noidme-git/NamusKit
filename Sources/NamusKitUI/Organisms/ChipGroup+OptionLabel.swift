import SwiftUI

/// An option's words in its chip: the symbol of the app's mark, where it gives one, then its title, struck through
/// where the option can't be had now and followed by the group's words for that where it gives them, then how many
/// results it has where the app gives a count, quieter than the title and in the person's digits; under them, its own
/// price where it has one. VoiceOver reads the words as the chip's one label, "Navy, 12" or "256 GB, 79,900 Indian
/// rupees, 10 percent off", and skips the symbol, whose meaning the app's words say.
struct ChipGroupOptionLabel: View {
    let option: FilterFacet.Option
    let isUnavailable: Bool
    let unavailableWords: LocalizedStringResource?
    let price: OptionPrice?

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        if let price {
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                words
                OptionPriceLine(price, isStruck: isUnavailable)
            }
        } else {
            words
        }
    }

    /// The mark, the title and the count, on one line.
    private var words: some View {
        HStack(alignment: .firstTextBaseline, spacing: ChipMetrics(theme.components.chip, in: theme).spacing) {
            if let mark = option.mark {
                Icon(systemImage: mark.systemImage, coloring: .inherited)
            }
            ChipGroupLook.title(of: option, isUnavailable: isUnavailable, unavailableWords: unavailableWords)
            if let count = option.count {
                CountText(count)
                    .textLook(ChipGroupLook.countLook(in: theme))
            }
        }
    }
}
