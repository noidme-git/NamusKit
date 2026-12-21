import SwiftUI

/// What a chip group shows of its limit and of its options' counts, and what VoiceOver and Voice Control hear of them.
enum ChipGroupLook {
    /// What VoiceOver hears of the group: a container named by its title, whose chips keep their own elements.
    static func accessibility(title: Text) -> ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.given(title)))
    }

    /// What VoiceOver hears of a chip besides its title, as a toggle: the app's words for its option's `mark`, then
    /// "Unavailable" where its option can't be had now, as a swatch picker's colour that can't be had reads, as its
    /// value, unless the group's `unavailableWords` say why after the title, as a slot picker's "Full" does, which
    /// VoiceOver reads there, once; nothing more otherwise. A chip that shows its option's count reads it after the
    /// title, "Navy, 12", so Voice Control answers to `countedTitle`, the title alone, as people say it. One value
    /// either way, so a chip keeps its identity, and VoiceOver's focus, as its option comes and goes.
    static func chipAccessibility(
        isUnavailable: Bool,
        unavailableWords: LocalizedStringResource? = nil,
        countedTitle: Text? = nil,
        mark: Text? = nil
    ) -> ViewAccessibility {
        ViewAccessibility(
            value: value(readsUnavailable: isUnavailable && unavailableWords == nil, mark: mark),
            inputLabels: countedTitle.map { [.given($0)] } ?? []
        )
    }

    /// What a chip reads after its title: the words for its option's `mark`, then "Unavailable" where it
    /// `readsUnavailable`, with the language's pause between them; nil for neither.
    private static func value(readsUnavailable: Bool, mark: Text?) -> ViewAccessibility.Words? {
        guard let mark else { return readsUnavailable ? .kit(KitWords.unavailable) : nil }
        let parts = readsUnavailable ? [mark, Text(KitWords.unavailable)] : [mark]
        return SpokenList.joined(parts).map { .given($0) }
    }

    /// What an option's chip says before its count, the same shown and read: its title; where the option can't be had
    /// now, its title struck through, then the group's `unavailableWords` where it gives them, such as a slot picker's
    /// "Full", outside the strike and after the language's comma, "9:00 – 11:00 AM, Full".
    static func title(
        of option: FilterFacet.Option,
        isUnavailable: Bool,
        unavailableWords: LocalizedStringResource?
    ) -> Text {
        guard isUnavailable else { return option.title }
        let struck = option.title.strikethrough()
        return unavailableWords.flatMap { SpokenList.joined([struck, Text($0)]) } ?? struck
    }

    /// The chip a group on one scrolling line brings into view, from what's `chosen` now and what was chosen
    /// `previously`: the first option, in the options' order, chosen now and not before. So as the group shows, with
    /// nothing before, its first chosen chip; as a person or the app chooses another, that one; and as one is cleared,
    /// none, so the line stays where the person left it. Nil for none.
    static func chipToShow(
        chosen: Set<String>,
        previously: Set<String> = [],
        in options: [FilterFacet.Option]
    ) -> String? {
        options.first { chosen.contains($0.id) && !previously.contains($0.id) }?.id
    }

    /// The look of an option's count after its title in a chip: the secondary role, at the size of the chip's title,
    /// so it reads as quieter than the title, in the palette's quieter text colour, which reads on a chip's surface
    /// whether it's chosen or not.
    static func countLook(in theme: ResolvedTheme) -> TextLook {
        TextLook(.secondary, textStyle: ChipMetrics(theme.components.chip, in: theme).text.textStyle)
    }

    /// Whether the chip for `option` takes taps: an enabled option's always does, and a disabled one's only while it's
    /// chosen, so a person can clear it, though not choose it again
    /// (``ChoosableOption/chosen(afterToggling:in:options:allowsMultiple:)``).
    static func isTakingTaps(_ option: FilterFacet.Option, chosen: Set<String>) -> Bool {
        option.isEnabled || chosen.contains(option.id)
    }

    /// "3 of 5": how many are chosen of the most that may be.
    static func count(_ chosen: Int, of limit: Int) -> Text {
        KitWords.part(Text(chosen, format: .number), of: Text(limit, format: .number))
    }
}

/// A chip group's spacing where it's drawn: its tokens over the theme's.
struct ChipGroupMetrics: Hashable {
    /// The space between chips on a line, and under the title.
    let spacing: CGFloat
    /// The space between lines of chips.
    let lineSpacing: CGFloat

    /// The metrics of a chip group with `tokens` in `theme`.
    init(_ tokens: ChipGroupTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
        lineSpacing = TokenSafety.spacing(tokens.lineSpacing, in: theme, standard: spacing)
    }
}
