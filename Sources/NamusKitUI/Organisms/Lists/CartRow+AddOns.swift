import SwiftUI

/// What a cart row shows of the extras attached to its line, such as installation or a longer warranty: each an
/// indented line under the row's words, what it is and what it costs; in the cart, where the app removes them, each
/// with a "Remove" of its own, which waits while the app works. The kit attaches none, so an extra the person didn't
/// attach never shows.
extension CartRowLook {
    /// The extras of `addOns` that show: those the person attached, in the app's order.
    static func attached(_ addOns: [CartLine.AddOn]) -> [CartLine.AddOn] {
        addOns.filter(\.isAttached)
    }

    /// How far an extra's line sits in from the row's words, at the leading edge, so it reads as a part of the line.
    static func addOnIndent(in theme: ResolvedTheme) -> CGFloat {
        theme.spacing.medium
    }

    /// What VoiceOver hears of an extra: one element, what it is, then what it costs as its value, such as
    /// "Installation, 499 Indian rupees".
    static func addOnAccessibility(_ addOn: CartLine.AddOn) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(.given(addOn.title)),
            value: addOn.price.map { PriceFormat.spokenValue($0) }
        )
    }

    /// What VoiceOver hears of an extra's "Remove": a button named by the extra, such as "Remove Installation", which
    /// Voice Control also answers to as "Remove", with "In progress" as its value while the app removes it
    /// (`isRemoving`). Activating it asks for the removal, as a tap does.
    static func removeAddOnAccessibility(_ addOn: CartLine.AddOn, isRemoving: Bool) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.given(KitWords.remove(addOn.title))),
            value: isRemoving ? InProgressAnnouncement.value : nil,
            activation: ViewAccessibility.ActionValue(addOn.id),
            inputLabels: [.given(KitWords.remove(addOn.title)), .kit(KitWords.removeLine)]
        )
    }

    /// Whether the removal of the extra `id` among the line's `addOns` starts, where it's attached and isn't among those
    /// the app is `removing` already; one that starts is written to `events` by its place among the line's extras, the
    /// line `lineID` redacted, never the extra's identifier.
    static func removeAddOn(
        _ id: CartLine.AddOn.ID,
        in addOns: [CartLine.AddOn],
        lineID: String,
        removing: Set<CartLine.AddOn.ID>,
        events: CartRowEvents
    ) -> Bool {
        guard !removing.contains(id), let index = addOns.firstIndex(where: { $0.id == id && $0.isAttached }) else {
            return false
        }
        events.addOnRemoved(index: index, id: lineID)
        return true
    }
}

/// An extra's words: what it is, in the secondary role, then what it costs, as a ``PriceText`` shows it, beside it, or
/// under it at accessibility text sizes. One element for VoiceOver.
struct CartRowAddOnWords: View {
    /// The extra.
    let addOn: CartLine.AddOn

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let layout = theme.sideBySideLayout(
            alignment: .firstTextBaseline,
            spacing: theme.spacing.xSmall,
            stackedSpacing: theme.spacing.xxSmall
        )
        layout {
            addOn.title
                .textRole(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let price = addOn.price {
                PriceText(price)
            }
        }
        .viewAccessibility(CartRowLook.addOnAccessibility(addOn))
    }
}

/// The extras attached to a line, as an order's lines and a line the app doesn't remove extras from show them: each
/// one's words, indented under the row's other words, and read among them.
struct CartRowAddOnLines: View {
    /// The extras that show.
    let addOns: [CartLine.AddOn]

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            ForEach(addOns) { addOn in
                CartRowAddOnWords(addOn: addOn)
            }
        }
        .padding(.leading, CartRowLook.addOnIndent(in: theme))
    }
}

/// The extras attached to a line in the cart, where the app removes them: each an indented row of its own, its words
/// then "Remove", beside them or under them at accessibility text sizes. Removing one waits on the app's work: the
/// button ignores taps, shows a spinner in its word's place and says "In progress", announced once; other extras' stay
/// as they are. Once the app is done the extra goes, as the app no longer gives it, or stays, as it does.
struct CartRowAddOns: View {
    /// The line's extras, in the app's order; those attached show.
    let addOns: [CartLine.AddOn]
    /// The line's identifier, which the log writes redacted.
    let lineID: String
    /// What the row writes to.
    let events: CartRowEvents
    /// The app's removal of an extra, awaited.
    let remove: @MainActor (CartLine.AddOn.ID) async -> Void

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    /// The extras the app is removing.
    @State private var removing: Set<CartLine.AddOn.ID> = []

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
            ForEach(CartRowLook.attached(addOns)) { addOn in
                let layout = theme.sideBySideLayout(
                    alignment: .firstTextBaseline,
                    spacing: theme.spacing.small,
                    stackedSpacing: theme.spacing.xxSmall
                )
                layout {
                    CartRowAddOnWords(addOn: addOn)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    removeButton(addOn)
                }
            }
        }
        .padding(.leading, CartRowLook.addOnIndent(in: theme))
    }

    /// The extra's "Remove", which waits while the app removes it.
    private func removeButton(_ addOn: CartLine.AddOn) -> some View {
        let isRemoving = removing.contains(addOn.id)
        let accessibility = CartRowLook.removeAddOnAccessibility(addOn, isRemoving: isRemoving)
        return Button {
            start(addOn.id)
        } label: {
            WorkingLabel(title: Text(KitWords.removeLine), isWorking: isRemoving)
        }
        .buttonStyle(TextButtonStyle())
        .disabled(isRemoving)
        .viewAccessibility(accessibility) { (id: CartLine.AddOn.ID) in
            start(id)
        }
    }

    /// Asks the app to remove the extra `id`, where it's attached and not being removed already, and waits on it.
    private func start(_ id: CartLine.AddOn.ID) {
        guard CartRowLook.removeAddOn(id, in: addOns, lineID: lineID, removing: removing, events: events) else {
            return
        }
        removing.insert(id)
        InProgressAnnouncement.announce(in: locale, through: announcer)
        Task { @MainActor in
            await remove(id)
            removing.remove(id)
        }
    }
}
