import SwiftUI
import Testing
@testable import NamusKitUI

struct CartLineTests {
    /// A shirt in the cart, with nothing more than a line needs.
    static let shirt = CartLine(
        id: "line-1",
        title: Text(verbatim: "Cotton shirt"),
        price: Price(amount: 499, currencyCode: "INR")
    )

    /// Installation, attached to a line.
    static let installation = CartLine.AddOn(
        id: "installation",
        title: Text(verbatim: "Installation"),
        price: Price(amount: 499, currencyCode: "INR"),
        isAttached: true
    )

    @Test("A line has no provider, caption, notes, highlights, delivery, add-ons or issue unless the app gives them")
    func nothingMoreByDefault() {
        let line = Self.shirt
        #expect(line.provider == nil)
        #expect(line.originalCaption == nil)
        #expect(line.offersNote == nil)
        #expect(line.limitNote == nil)
        #expect(line.highlights.isEmpty)
        #expect(line.delivery == nil)
        #expect(line.addOns.isEmpty)
        #expect(line.issue == nil)
    }

    @Test("A line keeps what the app gives, its highlights and its add-ons in the app's order")
    func keepsWhatTheAppGives() {
        let checked = Highlight(Text(verbatim: "Quality checked"), systemImage: "checkmark.seal")
        let ships = Highlight(Text(verbatim: "Ships from the store"), tone: .success)
        let delivery = DeliveryEstimate(isDeliverable: true, title: Text(verbatim: "Free delivery"))
        let warranty = CartLine.AddOn(id: "warranty", title: Text(verbatim: "Extended warranty"), price: nil)
        let line = CartLine(
            id: "line-1",
            title: Text(verbatim: "Washing machine"),
            details: Text(verbatim: "7 kg, white"),
            provider: Text(verbatim: "Sold by Example Store"),
            highlights: [checked, ships],
            price: Price(amount: 24_990, currencyCode: "INR"),
            originalPrice: Price(amount: 29_990, currencyCode: "INR"),
            originalCaption: Text(verbatim: "MRP"),
            offersNote: Text(verbatim: "2 offers applied"),
            delivery: delivery,
            limitNote: Text(verbatim: "Limit 2 per order"),
            addOns: [Self.installation, warranty],
            issue: Text(verbatim: "Doesn't deliver to the address chosen")
        )
        #expect(line.provider == Text(verbatim: "Sold by Example Store"))
        #expect(line.highlights == [checked, ships])
        #expect(line.originalCaption == Text(verbatim: "MRP"))
        #expect(line.offersNote == Text(verbatim: "2 offers applied"))
        #expect(line.delivery == delivery)
        #expect(line.limitNote == Text(verbatim: "Limit 2 per order"))
        #expect(line.addOns == [Self.installation, warranty])
        #expect(line.issue == Text(verbatim: "Doesn't deliver to the address chosen"))
    }

    /// A row is drawn again only when its line changes: a field that didn't count would leave its old words showing.
    @Test("Two lines that differ only in one of these are different lines")
    func eachCounts() {
        let plain = Self.shirt
        let changes: [(String, (inout CartLine) -> Void)] = [
            ("provider", { $0.provider = Text(verbatim: "Sold by Example Store") }),
            ("originalCaption", { $0.originalCaption = Text(verbatim: "MRP") }),
            ("offersNote", { $0.offersNote = Text(verbatim: "1 offer available") }),
            ("limitNote", { $0.limitNote = Text(verbatim: "Limit 2 per order") }),
            ("highlights", { $0.highlights = [Highlight(Text(verbatim: "Quality checked"))] }),
            ("delivery", { $0.delivery = DeliveryEstimate(isDeliverable: true) }),
            ("addOns", { $0.addOns = [Self.installation] }),
            ("issue", { $0.issue = Text(verbatim: "No longer sold") })
        ]
        for (field, change) in changes {
            var line = plain
            change(&line)
            #expect(line != plain, "\(field)")
        }
    }

    /// The kit never adds an extra to someone's order: an app passes an add-on attached only where the person
    /// attached it.
    @Test("An add-on isn't attached unless the app says it is")
    func addOnOffByDefault() {
        let addOn = CartLine.AddOn(id: "installation", title: Text(verbatim: "Installation"), price: nil)
        #expect(!addOn.isAttached)
        #expect(addOn.id == "installation")
        #expect(addOn.price == nil)
    }

    @Test("Two add-ons with one identifier but different words, price or state are different add-ons")
    func addOnFieldsCount() {
        let attached = Self.installation
        var other = attached
        other.title = Text(verbatim: "Installation and demo")
        #expect(other != attached)
        other = attached
        other.price = Price(amount: 0, currencyCode: "INR")
        #expect(other != attached)
        other = attached
        other.isAttached = false
        #expect(other != attached)
        #expect(other.id == attached.id)
    }
}
