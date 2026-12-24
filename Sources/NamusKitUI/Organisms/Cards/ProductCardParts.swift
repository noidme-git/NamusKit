import SwiftUI

/// The colours a product comes in, on its card: a swatch for each, up to `maximum`, and a count of the rest, read by
/// VoiceOver as how many there are.
///
/// - Used by: ``ProductCard``.
struct ProductCardSwatches: View {
    /// The product's colours, each once, in the app's order.
    let fills: [SwatchFill]
    /// How many show before the rest are counted.
    let maximum: Int

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let row = ProductCardLook.swatchRow(count: fills.count, maximum: maximum)
        if !fills.isEmpty {
            HStack(spacing: theme.spacing.xxSmall) {
                ForEach(fills.prefix(row.shown), id: \.self) { fill in
                    FilledSwatch(fill: fill)
                }
                if row.more > 0 {
                    Text(KitWords.overflow(row.more))
                        .textRole(.caption)
                }
            }
            .controlSize(.mini)
            .viewAccessibility(.reading(.kit(ProductCardLook.colours(fills.count))))
        }
    }
}

/// The heart on a product's card that saves the product: on a floating control's surface over a tile's photo, or as it
/// is beside a list card's words. VoiceOver skips it, as the card offers saving among its actions.
///
/// - Used by: ``ProductCard``.
struct ProductCardSaveToggle: View {
    /// Whether the product is saved, as the card writes a person's change of it.
    let isOn: Binding<Bool>
    /// The symbol's tone while the product is saved.
    let tone: Tone
    /// Whether it floats over the photo, on a surface of its own.
    let isFloating: Bool

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let toggle = Toggle(isOn: isOn) {
            Text(ProductCardLook.save)
        }
        .toggleStyle(.symbol(ProductCardLook.saveSymbol, tone: tone))
        if isFloating {
            toggle
                .padding(theme.spacing.xxSmall)
                .surface(.floatingControl, in: Circle())
                .viewAccessibility(.hidden)
        } else {
            toggle
                .viewAccessibility(.hidden)
        }
    }
}

/// The plus button on a product's card that puts the product in the cart, in the card's corner or its foot: a button
/// of its own, which VoiceOver reads, Voice Control answers to and Full Keyboard Access reaches by its name, "Add to
/// Cart", so the card offers no second add among its actions. While the app updates the cart it waits where it is,
/// disabled, so the card keeps its shape, with "In progress" as its value, which VoiceOver hears once as the wait
/// starts.
///
/// - Used by: ``ProductCard``.
struct ProductCardAddButton: View {
    /// Whether the app is updating the cart, so the button waits.
    let isWaiting: Bool
    /// What a tap does: the card's add, which writes it and plays the theme's success haptic.
    let action: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer

    var body: some View {
        IconButton(Text(ProductCardLook.addToCart), systemImage: ProductCardLook.addSymbol, style: .primary) {
            action()
        }
        .controlSize(ProductCardLook.addButtonSize)
        .disabled(isWaiting)
        .viewAccessibility(ButtonLoadingLook.accessibility(isLoading: isWaiting))
        .onChange(of: isWaiting) { _, isWaiting in
            guard isWaiting else { return }
            InProgressAnnouncement.announce(in: locale, through: announcer)
        }
    }
}
