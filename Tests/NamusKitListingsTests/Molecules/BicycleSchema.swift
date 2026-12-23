import Foundation
import NamusKitListings

/// A bicycle's schema and a road bicycle's content that keeps it, for the schema's checks: the range, the charger and
/// its type are asked only for an electric bicycle, and derailleur gears are offered only for a road or mountain one.
enum BicycleSchema {
    typealias Key = ListingAttribute.Key

    static let kind = Key.sample("kind")
    static let frameSize = Samples.frameSize
    static let range = Key.sample("range")
    static let chargerIncluded = Key.sample("charger-included")
    static let chargerType = Key.sample("charger-type")
    static let gears = Key.sample("gears")
    static let colours = Key.sample("colours")
    static let model = Key.sample("model")
    static let serial = Key.sample("serial")

    /// The day the samples are checked on: 15 January 2027.
    static let today = DateComponents(year: 2027, month: 1, day: 15)

    /// A choice of the options identified by `ids`, each titled by its identifier.
    static func listed(_ ids: [String]) -> ListingAttribute.Choice.Options {
        .listed(ids.map { ListingAttribute.Option(id: $0, title: $0) })
    }

    /// The attributes, in the order a form asks for them; the kind and the frame number can't change once live.
    static let attributes = [
        ListingAttribute(
            key: kind, title: "Kind", kind: .choice(.init(options: listed(["road", "mountain", "electric"]))),
            isRequired: true, isFixedOnceLive: true
        ),
        ListingAttribute(
            key: frameSize, title: "Frame size",
            kind: .number(bounds: 40...70, step: 1, measure: .length(.centimeters)), isRequired: true
        ),
        ListingAttribute(
            key: range, title: "Range", kind: .number(bounds: 10...300, step: 5, measure: .length(.kilometers)),
            isRequired: true, condition: .chosen(kind, anyOf: ["electric"])
        ),
        ListingAttribute(
            key: chargerIncluded, title: "Charger included", kind: .flag, condition: .chosen(kind, anyOf: ["electric"])
        ),
        ListingAttribute(
            key: chargerType, title: "Charger", kind: .choice(.init(options: listed(["standard", "fast"]))),
            condition: .isOn(chargerIncluded)
        ),
        ListingAttribute(
            key: gears, title: "Gears",
            kind: .choice(.init(options: .listed([
                .init(id: "single", title: "Single speed"),
                .init(id: "derailleur", title: "Derailleur", condition: .chosen(kind, anyOf: ["road", "mountain"]))
            ])))
        ),
        ListingAttribute(
            key: colours, title: "Colours",
            kind: .choice(.init(options: listed(["black", "white", "red"]), allowsMultiple: true, chosenCount: 1...3))
        ),
        ListingAttribute(key: model, title: "Model", kind: .choice(.init(options: .loaded(dependsOn: [kind])))),
        ListingAttribute(
            key: serial, title: "Frame number", kind: .text(length: 4...20, isMultiline: false), isFixedOnceLive: true
        )
    ]

    /// The schema: a title of 5 to 60 characters, 1 to 8 photos, a price from 10 to 20,000, and a locality.
    static let schema = ListingSchema(
        title: .init(length: 5...60),
        details: .init(length: 0...500),
        photos: 1...8,
        price: .init(bounds: 10...20_000),
        requiresLocality: true,
        attributes: attributes
    )

    /// A road bicycle's content, with no problems.
    static let valid = ListingContent(
        title: "Road bicycle, 56 cm frame",
        details: "Serviced last spring.",
        pricing: Listing.Pricing(amount: 450, currencyCode: "EUR", isNegotiable: true),
        attributes: [
            kind: .choice(["road"]), frameSize: .number(56), gears: .choice(["derailleur"]),
            colours: .choice(["black", "red"]), serial: .text("WX1234")
        ],
        photos: [Listing.Photo(id: .sample("photo-1"))],
        locality: Listing.Locality(name: "Riverside")
    )

    /// The problems of ``valid`` once `change` is made to it.
    static func problems(after change: (inout ListingContent) -> Void) -> [ListingProblem] {
        var content = valid
        change(&content)
        return schema.problems(in: content, today: today)
    }
}
