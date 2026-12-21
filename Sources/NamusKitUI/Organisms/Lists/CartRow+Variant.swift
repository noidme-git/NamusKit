import SwiftUI

/// What a cart row's options do where the app lets people change them in the cart, such as a shirt's colour or size:
/// they show as a chip after the row's words, with a chevron saying it opens a choice, and a tap tells the app, which
/// shows the choices.
extension CartRowLook {
    /// The symbol after the options in their chip, saying it opens a choice.
    static let variantSymbol = "chevron.down"

    /// What the options chip runs, as a tap or VoiceOver's activation does.
    enum VariantAction: Hashable, Sendable {
        /// Let the person change the line's options.
        case change
    }

    /// The options the row shows as a chip that changes them: the line's `details`, where the app lets people change
    /// them, `changesVariant`; nil where it doesn't, or the line has none, and the row's words show any it has.
    static func variantChip(details: Text?, changesVariant: Bool) -> Text? {
        changesVariant ? details : nil
    }

    /// What VoiceOver hears of the options chip: the options, `details`, as a button, which Voice Control answers to,
    /// then that it changes them. It's the first of the controls drawn after the words, so it's read after the
    /// checkbox and before the stepper. Activating it runs ``VariantAction/change``, as a tap does.
    static func variantAccessibility(details: Text) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.given(details)),
            hint: .kit(changeVariantHint),
            activation: ViewAccessibility.ActionValue(VariantAction.change),
            inputLabels: [.given(details)]
        )
    }

    /// Writes that a person asked to change the line `id`'s options to `events`, its identifier redacted, then runs
    /// the app's `handler`, which shows the choices.
    static func changeVariant(id: String, events: CartRowEvents, handler: () -> Void) {
        events.variantTapped(id: id)
        handler()
    }

    /// "Changes the options": what VoiceOver says the options chip does.
    static var changeVariantHint: LocalizedStringResource {
        LocalizedStringResource(
            "Changes the options",
            bundle: #bundle,
            comment: """
                VoiceOver's hint for the button showing the options of a line in a shopping cart, such as its colour \
                and size: activating it lets the person choose others.
                """
        )
    }
}

/// A cart row's options chip: the line's options, such as its colour and size, with a chevron after them, as a button
/// that tells the app to show the choices. It plays no haptic, as the system's buttons don't, and its label takes taps
/// over the minimum area.
struct CartRowVariantChip: View {
    /// The line's options, which the chip shows and VoiceOver reads.
    let details: Text
    /// What a tap, or VoiceOver's activation, does: writes it, then tells the app.
    let change: () -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Button(action: change) {
            ChipButtonLabel(title: details, trailingSystemImage: CartRowLook.variantSymbol)
        }
        .buttonStyle(MarkButtonStyle(focusShape: ChipToggle.focusShape(in: theme)))
        .viewAccessibility(CartRowLook.variantAccessibility(details: details)) { (_: CartRowLook.VariantAction) in
            change()
        }
    }
}
