import NamusKitUI
import SwiftUI

/// The samples of the components that show and take content: ratings, tags, section headers, long words, facts,
/// where things go, rows that open, delivery promises, and a listing's declarations.
///
/// The gallery groups samples by what the component is about, not by the folder its code sits in: the rating picker,
/// a control in `Molecules/Controls`, is here beside the tags and facts it's shown with on a product or a review, as
/// the page indicator is with the progress samples.
enum ContentSample: String, CaseIterable {
    case ratingPicker
    case ratingPickerUnset
    case ratingPickerDisabled
    case ratingPickerLabels
    case tagList
    case tagListPlain
    case sectionHeader
    case sectionHeaderPlain
    case expandableText
    case expandableTextExpanded
    case factRow
    case factRowConcealed
    case factRowEmphasized
    case factList
    case factListCollapsed
    case factListLines
    case locationLine
    case locationLineStatuses
    case disclosureRow
    case disclosureRowExpanded
    case disclosureRowStyle
    case deliveryPromiseLine
    case deliveryPromiseLineCompact
    case deliveryPromiseLineUnavailable
    case productDeclarations
}

/// One of the content samples, drawn with the theme above it.
struct ContentSampleView: View {
    let sample: ContentSample

    // The samples' words are shown as they are, so they never reach the kit's String Catalog.
    private static let width: CGFloat = 320
    static let interests = ["Hiking", "Jazz", "Cooking", "Travel", "Photography"]
    static let specifications = [("Brand", "Acme"), ("Colour", "Navy"), ("Material", "Cotton"), ("Fit", "Regular")]
        .map { Fact(id: $0.0, label: Text(verbatim: $0.0), value: .shown(Text(verbatim: $0.1))) }
    static let shared: Set<String> = ["Jazz", "Travel"]
    static let highlights = ["Noise cancelling", "30-hour battery", "Folds flat", "Pairs with two devices at once"]
        .map { Text(verbatim: $0) }
    static let ratingWords = ["Hated it", "Disliked it", "It was fine", "Liked it", "Loved it"]
        .map { Text(verbatim: $0) }
    static let answer = "Yes, until it ships: open the order and choose Cancel."
    static let description = String(
        repeating: "Soft cotton, cut for an easy fit, with a pocket at the chest and a curved hem. ",
        count: 4
    )

    var body: some View {
        switch sample {
        case .ratingPicker:
            RatingPicker(selection: .constant(3))
        case .ratingPickerUnset:
            RatingPicker(String("Delivery"), selection: .constant(0))
        case .ratingPickerDisabled:
            RatingPicker(selection: .constant(4))
                .disabled(true)
        case .ratingPickerLabels:
            RatingPicker(selection: .constant(4), labels: Self.ratingWords)
        case .tagList:
            TagList(Self.interests, highlighted: Self.shared)
                .frame(width: Self.width)
        case .tagListPlain:
            TagList(["Waterproof", "Vegan leather", "Machine washable"])
                .frame(width: Self.width)
        case .sectionHeader:
            SectionHeader(String("Similar items"), count: 24, actionTitle: String("See all")) {}
                .frame(width: Self.width)
        case .sectionHeaderPlain:
            SectionHeader(String("Recent"))
                .frame(width: Self.width)
        case .expandableText:
            ExpandableText(Self.description)
                .frame(width: Self.width)
        case .expandableTextExpanded:
            ExpandableText(Self.description, isExpanded: .constant(true))
                .frame(width: Self.width)
        case .factRow:
            FactRow(Fact(id: "height", label: Text(verbatim: "Height"), value: .shown(Text(verbatim: "5′ 8″"))))
                .frame(width: Self.width)
        case .factRowConcealed:
            FactRow(Fact(id: "income", label: Text(verbatim: "Income"), value: .concealed))
                .frame(width: Self.width)
        case .factRowEmphasized:
            FactRow(
                Fact(id: "total", label: Text(verbatim: "Total"), value: .shown(Text(verbatim: "₹1,499"))),
                isEmphasized: true
            )
            .frame(width: Self.width)
        case .factList:
            FactList(Text(verbatim: "Specifications"), facts: Array(Self.specifications.prefix(3)))
                .frame(width: Self.width)
        case .factListCollapsed:
            FactList(Text(verbatim: "Specifications"), facts: Self.specifications, collapsedCount: 2)
                .frame(width: Self.width)
        case .productDeclarations:
            ProductDeclarations(
                Text(verbatim: "Product details"),
                netQuantity: .init(Text(verbatim: "Net quantity"), value: Text(verbatim: "500 g")),
                origin: .init(Text(verbatim: "Country of origin"), value: Text(verbatim: "India")),
                maker: .init(Text(verbatim: "Packed by"), value: Text(verbatim: "A packer, Pune 411001")),
                customerCare: .init(Text(verbatim: "Customer care"), value: Text(verbatim: "care@example.com")),
                more: [Fact(id: "returns", label: Text(verbatim: "Returns"), value: .shown(Text(verbatim: "7 days")))],
                collapsedCount: 4
            )
            .frame(width: Self.width)
        case .factListLines:
            FactList(Text(verbatim: "Highlights"), lines: Self.highlights, collapsedCount: 3)
                .frame(width: Self.width)
        case .locationLine:
            LocationLine(String("Deliver to Asha, Bengaluru 560001")) {}
                .frame(width: Self.width)
        case .locationLineStatuses:
            VStack(alignment: .leading) {
                LocationLine(String("Add a delivery address"), status: .notSet) {}
                LocationLine(String("Finding where you are"), status: .detecting) {}
                LocationLine(String("Nothing is delivered to 744101 yet"), status: .notServiceable) {}
            }
            .frame(width: Self.width)
        case .disclosureRow:
            DisclosureRow(String("Can I cancel after paying?")) {
                Text(verbatim: Self.answer)
            }
            .frame(width: Self.width)
        case .disclosureRowExpanded:
            DisclosureRow(String("Can I cancel after paying?"), isExpanded: .constant(true)) {
                Text(verbatim: Self.answer)
            }
            .frame(width: Self.width)
        case .disclosureRowStyle:
            DisclosureGroup(String("Delivery")) {
                Text(verbatim: "Free on orders over ₹499.")
            }
            .disclosureGroupStyle(DisclosureRowStyle())
            .frame(width: Self.width)
        case .deliveryPromiseLine:
            DeliveryPromiseSample(style: .full)
                .frame(width: Self.width)
        case .deliveryPromiseLineCompact:
            DeliveryPromiseSample(style: .compact)
                .frame(width: Self.width)
        case .deliveryPromiseLineUnavailable:
            DeliveryPromiseLine(
                DeliveryEstimate(
                    isDeliverable: false,
                    title: Text(verbatim: "Not delivered to 744101"),
                    notes: [Text(verbatim: "Try another address")]
                )
            )
            .frame(width: Self.width)
        }
    }
}

/// A delivery promise counted from when it first appears, so its cut-off counts down rather than passing: standard
/// delivery in two days, if ordered in the next 3 hours 20 minutes, or express delivery tomorrow, for a fee.
private struct DeliveryPromiseSample: View {
    let style: DeliveryPromiseLine.Style

    @State private var start = Date.now

    var body: some View {
        let day: TimeInterval = 24 * 60 * 60
        DeliveryPromiseLine(
            DeliveryEstimate(
                isDeliverable: true,
                title: Text(verbatim: "Standard delivery"),
                arrival: start.addingTimeInterval(2 * day)...start.addingTimeInterval(2 * day),
                cutoff: start.addingTimeInterval(200 * 60)
            ),
            alternative: DeliveryEstimate(
                isDeliverable: true,
                title: Text(verbatim: "Express delivery"),
                arrival: start.addingTimeInterval(day)...start.addingTimeInterval(day),
                fee: Price(amount: 60, currencyCode: "INR")
            ),
            style: style,
            cutoffTitle: Text(verbatim: "Order in the next")
        )
    }
}
