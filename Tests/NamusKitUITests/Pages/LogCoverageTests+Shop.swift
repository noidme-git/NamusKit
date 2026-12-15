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

    /// Draws a ``VariantPicker`` whose dimensions are named with the app's text, asked to show what's missing, then
    /// chooses, clears and opens the size chart through the seams its pickers and its button call, and returns what it
    /// writes.
    static func driveVariantPicker(_ log: Log) -> [Written] {
        let dimension = VariantDimension(
            id: appText,
            title: Text(verbatim: appText),
            options: [
                .init(id: appText, name: Text(verbatim: appText)),
                .init(id: "b", name: Text(verbatim: appText), stock: .outOfStock)
            ],
            offersSizeChart: true
        )
        _ = Stage(
            VariantPicker([dimension], selection: .constant([:]), showsMissing: true) {}
                .environment(\.announcer, Announcer { _ in })
                .frame(width: 360)
                .log(log)
        )
        let events = VariantPickerEvents(log: log)
        let selection = HeldValue<[String: String]>([:])
        VariantPickerLook.choose("b", in: dimension, at: 0, selection: selection.binding, events: events)
        VariantPickerLook.choose(nil, in: dimension, at: 0, selection: selection.binding, events: events)
        VariantPickerLook.openSizeChart(dimension: 0, events: events) {}
        return [
            Written(.warning, "missingRequired dimension=0"),
            Written(.info, "chosen dimension=0 option=1"),
            Written(.warning, "unavailableChosen dimension=0"),
            Written(.info, "cleared dimension=0"),
            Written(.info, "sizeChartTapped dimension=0")
        ]
    }

    /// Draws a ``DeliveryCheck`` for a code given as the app's text, then shows the app's estimate, and taps Check with
    /// a refused code and a taken one, runs a check that fails, and taps Change, through the seams its button, its
    /// task and its Change button call, and returns what it writes.
    static func driveDeliveryCheck(_ log: Log) -> [Written] {
        func check(_ estimate: DeliveryEstimate?) -> some View {
            DeliveryCheck(postalCode: .constant(appText), estimate: estimate) { _ in }
                .environment(\.announcer, Announcer { _ in })
                .frame(width: 360)
                .log(log)
        }
        let stage = Stage(check(nil))
        stage.show(check(DeliveryEstimate(isDeliverable: true, acceptsPaymentOnDelivery: true)))
        let events = DeliveryCheckEvents(log: log)
        let quiet = Announcer { _ in }
        let english = Locale(identifier: "en")
        _ = DeliveryCheckLook.tapCheck(
            code: appText,
            isValid: { _ in false },
            events: events,
            locale: english,
            announcer: quiet
        )
        _ = DeliveryCheckLook.tapCheck(
            code: appText,
            isValid: { _ in true },
            events: events,
            locale: english,
            announcer: quiet
        )
        events.checkFailed(DeliveryCheckFailure.offline)
        DeliveryCheckLook.change(events: events)
        return [
            Written(.info, "result deliverable=true payOnDelivery=true"),
            Written(.warning, "invalidFormat"),
            Written(.info, "checkTapped"),
            Written(.debug, "checking"),
            Written(.error, "checkFailed error=DeliveryCheckFailure.offline"),
            Written(.info, "changeTapped")
        ]
    }

    /// Why a check failed.
    private enum DeliveryCheckFailure: Error {
        /// As a network would.
        case offline
    }
}
