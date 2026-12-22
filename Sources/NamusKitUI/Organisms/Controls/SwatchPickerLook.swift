import SwiftUI

/// Which swatches a picker shows, what VoiceOver hears of them, and what a tap does.
enum SwatchPickerLook {
    /// The options shown, each with its position in `options`: the first `maximumShown`, and the chosen one where it's
    /// past them, until a person shows all. The chosen one past them keeps its own position, which its button reads
    /// and writes.
    static func shown(
        _ options: [SwatchPicker.Option],
        maximumShown: Int?,
        chosen: String?,
        isShowingAll: Bool
    ) -> [(offset: Int, element: SwatchPicker.Option)] {
        let all = Array(options.enumerated())
        guard let maximumShown, !isShowingAll, options.count > max(maximumShown, 0) else { return all }
        var shown = Array(all.prefix(max(maximumShown, 0)))
        if let chosen, !shown.contains(where: { $0.element.id == chosen }),
           let option = all.first(where: { $0.element.id == chosen }) {
            shown.append(option)
        }
        return shown
    }

    /// The swatch VoiceOver moves to once "+3" shows them all: the first, in order, that wasn't shown, since the chip
    /// that held the focus goes; nil where every swatch showed already.
    static func firstRevealed(_ options: [SwatchPicker.Option], maximumShown: Int?, chosen: String?) -> String? {
        let shownBefore = shown(options, maximumShown: maximumShown, chosen: chosen, isShowingAll: false)
        let shownIDs = Set(shownBefore.map(\.element.id))
        return options.first { !shownIDs.contains($0.id) }?.id
    }

    /// "+3": the chip that counts the swatches not shown yet, in the locale's digits.
    static func overflowText(_ count: Int) -> Text {
        Text(count, format: .number.sign(strategy: .always()))
    }

    /// What VoiceOver hears of the "+3" chip: a button, "Show 3 more".
    static func overflowAccessibility(_ count: Int) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.kit(LocalizedStringResource(
                "Show \(count) more",
                bundle: #bundle,
                comment: "The button after the colours or patterns shown that shows the rest: Show 3 more."
            ))),
            minimumHitSide: HitArea.minimumSize
        )
    }

    /// What VoiceOver hears of the picker: a container named by its title, whose swatches keep their own elements.
    static func containerAccessibility(title: Text) -> ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.given(title)))
    }

    /// The options of `dimension` a swatch picker shows: each one with a swatch, available as its stock says, at its
    /// own price, and the price it sold at where it's on sale.
    static func options(of dimension: VariantDimension) -> [SwatchPicker.Option] {
        dimension.options.compactMap { option in
            option.swatch.map { fill in
                SwatchPicker.Option(
                    id: option.id,
                    name: option.name,
                    fill: fill,
                    isAvailable: option.stock.isAvailable,
                    price: option.price,
                    originalPrice: option.originalPrice
                )
            }
        }
    }

    /// What VoiceOver hears of the swatch for `option`, at `index`: its name, then its price and its discount where it
    /// `readsPrice`, as a tile shows them, "Unavailable" where it's out of stock, "Selected" while it's chosen; Voice
    /// Control answers to its name, and activating it chooses it.
    static func accessibility(
        _ option: SwatchPicker.Option,
        isSelected: Bool,
        index: Int,
        readsPrice: Bool = false
    ) -> ViewAccessibility {
        let price = readsPrice ? option.ownPrice.map(OptionPriceLook.spoken) : nil
        return ViewAccessibility(
            label: .words(.given(price.flatMap { SpokenList.joined([option.name, $0]) } ?? option.name)),
            value: option.isAvailable ? nil : .kit(KitWords.unavailable),
            traits: isSelected ? .isSelected : [],
            activation: ViewAccessibility.ActionValue(index),
            inputLabels: [.given(option.name)],
            minimumHitSide: HitArea.minimumSize
        )
    }

    /// What a tap on the swatch for `option`, at `index`, does: chooses it, written to `events`; nothing where it's
    /// chosen already. Returns whether the choice moved.
    @discardableResult
    static func choose(
        _ option: SwatchPicker.Option,
        at index: Int,
        selection: Binding<String?>,
        events: SwatchPickerEvents
    ) -> Bool {
        guard selection.wrappedValue != option.id else { return false }
        events.chosen(index: index)
        selection.wrappedValue = option.id
        return true
    }

    /// What "+3" does: writes it, then shows every swatch in the standard motion of `motion`.
    static func showAll(_ isShowingAll: Binding<Bool>, motion: Theme.MotionStyle, events: SwatchPickerEvents) {
        events.showAll()
        withAnimation(motion.animation(.standard)) {
            isShowingAll.wrappedValue = true
        }
    }
}
