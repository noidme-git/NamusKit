import NamusKitUI
import SwiftUI

/// What the samples of choosing a window of time, a plan to pay by, a version with a price of its own and a filter in
/// two panes show: the slot picker's delivery windows, the installment plan picker's plans, a phone's storage and a
/// filter sheet's panes.
extension InputSampleView {
    /// The width of the pickers that take a screen's width.
    static let sectionWidth: CGFloat = 360

    /// The time zone the delivery windows are counted in.
    static let windowsTimeZone = TimeZone(identifier: "Asia/Kolkata") ?? .gmt

    /// Two delivery windows on Friday 18 December 2026, the morning's full, and three on the Saturday: one free, one
    /// with few left, chosen, and one with a fee.
    static let windows: [TimeSlot] = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = windowsTimeZone
        let window = { (id: String, day: Int, hour: Int, availability: TimeSlot.Availability, fee: Decimal?) in
            let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour)) ?? .distantPast
            return TimeSlot(
                id: id,
                interval: DateInterval(start: start, duration: 2 * 60 * 60),
                availability: availability,
                fee: fee.map { Price(amount: $0, currencyCode: "INR") }
            )
        }
        return [
            window("fri-am", 18, 9, .full, 30),
            window("fri-pm", 18, 14, .available, 30),
            window("sat-am", 19, 9, .available, 0),
            window("sat-noon", 19, 11, .limited(Text(verbatim: "2 left")), 30),
            window("sat-pm", 19, 18, .available, 50)
        ]
    }()

    /// Three monthly plans, the shortest chosen with its interest waived, and the longest not open to this purchase,
    /// for the app's reason.
    static let plans: [InstallmentPlan] = {
        let rupees = { (amount: Decimal) in Price(amount: amount, currencyCode: "INR") }
        return [
            InstallmentPlan(
                id: "3",
                paymentCount: 3,
                payment: rupees(2_500),
                interest: rupees(0),
                total: rupees(7_500),
                isInterestWaived: true
            ),
            InstallmentPlan(
                id: "6",
                paymentCount: 6,
                payment: rupees(1_300),
                interest: rupees(300),
                annualInterestRate: Decimal(string: "0.15"),
                total: rupees(7_800)
            ),
            InstallmentPlan(
                id: "12",
                paymentCount: 12,
                payment: rupees(680),
                interest: rupees(660),
                total: rupees(8_160),
                isEligible: false,
                ineligibleReason: Text(verbatim: "Orders over ₹10,000")
            )
        ]
    }()

    /// A phone's storage: 128 GB at the phone's price, 256 GB dearer and on sale, and 512 GB dearer and out of stock.
    static let storage: VariantDimension = {
        let rupees = { (amount: Decimal) in Price(amount: amount, currencyCode: "INR") }
        return VariantDimension(
            id: "storage",
            title: Text(verbatim: "Storage"),
            options: [
                VariantDimension.Option(id: "128", name: Text(verbatim: "128 GB")),
                VariantDimension.Option(
                    id: "256",
                    name: Text(verbatim: "256 GB"),
                    price: rupees(79_900),
                    originalPrice: rupees(88_900)
                ),
                VariantDimension.Option(
                    id: "512",
                    name: Text(verbatim: "512 GB"),
                    stock: .outOfStock,
                    price: rupees(99_900)
                )
            ]
        )
    }()

    /// A sheet of a shop's filters in two panes: the brands, two chosen, open beside the rail; the rating, chosen; and
    /// the price.
    static var filterSheetPanes: some View {
        let brand = FilterFacet(
            id: "brand",
            title: Text(verbatim: "Brand"),
            kind: .options(
                ["Brand 1", "Brand 2", "Brand 3"].map { FilterFacet.Option(id: $0, title: Text(verbatim: $0)) },
                allowsMultiple: true
            )
        )
        var choice = facetChoices
        choice.set(.options(["Brand 1", "Brand 3"]), for: brand)
        return FilterSheet([brand, rating, price], selection: .constant(choice), resultCount: 128) {}
            .filterSheetStyle(.panes)
            .frame(width: sectionWidth, height: 520)
    }
}
