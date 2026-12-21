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
}

/// A cart row's limit note: the app's words about the most one order may hold, in the caption role, from the leading
/// edge, wrapping as they need. It only draws: VoiceOver hears the words with the stepper's number, the one place a
/// person changing the quantity is, so it skips them here.
struct CartRowLimitNote: View {
    /// The app's words.
    let note: Text

    var body: some View {
        note
            .textRole(.caption)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .viewAccessibility(.hidden)
    }
}
