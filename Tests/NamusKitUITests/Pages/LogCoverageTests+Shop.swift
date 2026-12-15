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

    /// Draws a ``CartRow`` for a sold-out line named and identified with the app's text, then a line whose price went
    /// up, then saves, moves and removes through the seams its buttons, its stepper's trash and VoiceOver's actions
    /// call, and returns what it writes.
    static func driveCartRow(_ log: Log) -> [Written] {
        var line = CartLine(
            id: appText,
            title: Text(verbatim: appText),
            details: Text(verbatim: appText),
            price: Price(amount: 499, currencyCode: "INR"),
            stock: .outOfStock
        )
        func row(_ line: CartLine) -> some View {
            CartRow(line, quantity: .constant(1), onSaveForLater: {}, onRemove: {}).frame(width: 360).log(log)
        }
        let stage = Stage(row(line))
        line.stock = .inStock
        line.previousPrice = Price(amount: 399, currencyCode: "INR")
        stage.show(row(line))
        let events = CartRowEvents(log: log)
        CartRowLook.run(.saveForLater, id: appText, from: .control, events: events) {}
        CartRowLook.run(.moveToCart, id: appText, from: .accessibility, events: events) {}
        CartRowLook.run(.remove, id: appText, from: .control, events: events) {}
        return [
            Written(.warning, "outOfStockShown status=outOfStock"),
            Written(.debug, "priceChangedShown direction=up"),
            Written(.info, "savedForLater item=<redacted> source=control"),
            Written(.info, "movedToCart item=<redacted> source=accessibility"),
            Written(.info, "removed item=<redacted> source=control")
        ]
    }
}
