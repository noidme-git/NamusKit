import SwiftUI

/// What a cart row says once its quantity stops at the line's limit: the app's words about the most one order may
/// hold, such as its limit per order, under the controls, so a person whose plus stopped working is told why.
extension CartRowLook {
    /// Whether `line`'s limit note shows in the cart at `quantity`: where the app gives one, the line can be bought,
    /// and the quantity is at the line's limit or above it, as when the app lowered it there. Where the stock left
    /// stops the quantity first, the stock's own words say so.
    static func showsLimitNote(_ line: CartLine, quantity: Int) -> Bool {
        line.limitNote != nil && quantityRange(for: line) != nil && quantity >= max(line.maximumQuantity, 1)
    }

    /// What VoiceOver hears of the limit note: the app's words, `note`, one element, read after the row's controls.
    static func limitNoteAccessibility(_ note: Text) -> ViewAccessibility {
        .reading(.given(note))
    }

    /// What a row does as its limit note goes from showing, `wasShown`, to `isShown`, or shows as the row appears,
    /// where the two are the same: where it shows, it's written to `events`; and whether VoiceOver moves to it, which
    /// it does only as the note comes to show, so a row that appears with it, as a cart scrolls, never takes VoiceOver
    /// from where the person is. The kit can't speak the app's words for it, so it moves VoiceOver to them, once.
    static func limitNoteChanged(wasShown: Bool, isShown: Bool, events: CartRowEvents) -> Bool {
        guard isShown else { return false }
        events.limitShown()
        return !wasShown
    }
}

/// A cart row's limit note: the app's words about the most one order may hold, in the caption role, from the leading
/// edge, wrapping as they need. It only draws; the row moves VoiceOver to it.
struct CartRowLimitNote: View {
    /// The app's words.
    let note: Text

    var body: some View {
        note
            .textRole(.caption)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .viewAccessibility(CartRowLook.limitNoteAccessibility(note))
    }
}
