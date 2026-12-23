import SwiftUI

/// What a chip draws and what VoiceOver hears of it, by its state and its tokens: its surface, its leading symbol, and
/// how its title is read.
struct ChipLook: Hashable {
    /// The symbol a selected chip leads with.
    static let selectionSymbol = "checkmark"

    /// Whether the chip is selected.
    let isSelected: Bool
    /// The tone it's drawn in without being selected, unless selection overrides it.
    let tone: Tone?
    /// Whether people act on the chip itself, as on a toggle.
    let isInteractive: Bool
    /// The chip tokens where it's drawn: its material, edge and selected tone, over the theme's.
    let tokens: ChipTokens

    /// The look of a chip, selected or in a tone or neither, with `tokens`; selection wins over a tone.
    init(isSelected: Bool, tone: Tone? = nil, isInteractive: Bool = false, tokens: ChipTokens = ChipTokens()) {
        self.isSelected = isSelected
        self.tone = isSelected ? nil : tone
        self.isInteractive = isInteractive
        self.tokens = tokens
    }

    /// The surface the chip asks for, as its tokens give it (``ChipTokens/request(isSelected:tone:isInteractive:)``).
    var request: SurfaceRequest {
        tokens.request(isSelected: isSelected, tone: tone, isInteractive: isInteractive)
    }

    /// The symbol before the title: the checkmark while selected, else the chip's own, if it has one.
    func symbol(_ systemImage: String?) -> String? {
        isSelected ? Self.selectionSymbol : systemImage
    }

    /// What VoiceOver hears of the symbol and title: one element, their words, selected while the chip is selected;
    /// nothing more for a tone, which the app says in words. The accessory stays its own elements.
    var titleAccessibility: ViewAccessibility {
        titleAccessibility(reading: nil)
    }

    /// What VoiceOver hears of the symbol and title, as ``titleAccessibility``, read by `words` where a component gives
    /// them in place of the title's own, as a filter's token titled by a range reads its facet first, "Price, From
    /// 500 to 2,000"; by their own words where it gives none.
    func titleAccessibility(reading words: ViewAccessibility.Words?) -> ViewAccessibility {
        ViewAccessibility(
            element: .combined,
            label: words.map { .words($0) } ?? .own,
            traits: isSelected ? .isSelected : []
        )
    }
}
