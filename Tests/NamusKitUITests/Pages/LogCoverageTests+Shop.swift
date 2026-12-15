import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// Draws a ``ProductCard`` for a product named and identified with the app's text, then opens, saves, adds and
    /// asks why it shows through the seams its button, its heart, its plus button, its menu and VoiceOver's actions
    /// call, and returns what it writes.
    static func driveProductCard(_ log: Log) -> [Written] {
        let product = ProductSummary(
            id: appText,
            title: Text(verbatim: appText),
            subtitle: Text(verbatim: appText),
            price: Price(amount: 499, currencyCode: "INR"),
            highlights: [Highlight(Text(verbatim: appText))],
            stock: .limited(remaining: 2),
            isSponsored: true
        )
        _ = Stage(ProductCard(product, isSaved: .constant(false), onAdd: {}, onOpen: {}).frame(width: 180).log(log))
        let events = ProductCardEvents(log: log)
        let isSaved = HeldValue(false)
        ProductCardLook.open(appText, events: events) {}
        let heart = ProductCardLook.saved(isSaved.binding, events: events)
        heart.wrappedValue = true
        ProductCardLook.perform(.add, from: .control, with: .init(onAdd: {}), events: events)
        ProductCardLook.perform(.unsave, from: .menu, with: .init(isSaved: isSaved.binding), events: events)
        ProductCardLook.perform(.explain, from: .accessibility, with: .init(onExplain: {}), events: events)
        return [
            Written(.debug, "appeared item=<redacted>"),
            Written(.info, "opened item=<redacted>"),
            Written(.info, "saveToggled isOn=true source=control"),
            Written(.info, "quickAdded source=control"),
            Written(.info, "saveToggled isOn=false source=menu"),
            Written(.info, "explainTapped source=accessibility")
        ]
    }
}
