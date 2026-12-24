import Foundation
import NamusKitCore
import NamusKitListings
import SwiftUI

extension RawRepresentable where RawValue == String {
    /// The value whose text is `text`, for samples whose text is known to pass the type's check.
    static func sample(_ text: String) -> Self {
        guard let value = Self(rawValue: text) else {
            preconditionFailure("\(Self.self) refuses the sample text \(text)")
        }
        return value
    }
}

/// Invented, neutral sample data: bicycles for sale between "seller-1" and "buyer-1", priced in euros, on dates around
/// one fixed moment.
enum Samples {
    typealias Key = ListingAttribute.Key

    static let seller = PersonID.sample("seller-1")
    static let buyer = PersonID.sample("buyer-1")
    static let stranger = PersonID.sample("passer-by-1")

    /// 15 January 2027, 08:00 UTC.
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// The moment `days` days after ``now``, or before it for a negative count.
    static func day(_ days: Int) -> Date {
        now.addingTimeInterval(Double(days) * 86_400)
    }

    static let bicycles = ListingCategory.ID.sample("bicycles")

    static let kind = Key.sample("kind")
    static let frameSize = Key.sample("frame-size")
    static let year = Key.sample("year")
    static let deposit = Key.sample("deposit")
    static let lights = Key.sample("lights")
    static let colours = Key.sample("colours")
    static let model = Key.sample("model")
    static let serial = Key.sample("serial")
    static let available = Key.sample("available")
    static let sensor = Key.sample("sensor")

    /// A choice of the options identified by `ids`, each titled by its identifier capitalised.
    static func listed(_ ids: [String]) -> ListingAttribute.Choice.Options {
        .listed(ids.map { ListingAttribute.Option(id: $0, title: $0.capitalized) })
    }

    /// A bicycle's attributes, in the order a form asks for them: the model's options load for the kind chosen, and
    /// the lights are asked only for an electric bicycle.
    static let attributes = [
        ListingAttribute(
            key: kind, title: "Kind", kind: .choice(.init(options: listed(["road", "mountain", "electric"]))),
            isRequired: true
        ),
        ListingAttribute(
            key: frameSize, title: "Frame size",
            kind: .number(bounds: 40...70, step: 1, measure: .length(.centimeters)), isRequired: true
        ),
        ListingAttribute(key: year, title: "Year", kind: .number(bounds: 1990...2030, step: 1, measure: .year)),
        ListingAttribute(key: deposit, title: "Deposit", kind: .money(bounds: 0...500, period: nil)),
        ListingAttribute(
            key: lights, title: "Lights", kind: .flag, condition: .chosen(kind, anyOf: ["electric"])
        ),
        ListingAttribute(
            key: colours, title: "Colours",
            kind: .choice(.init(
                options: listed(["black", "white", "red"]), allowsMultiple: true, chosenCount: 1...2
            ))
        ),
        ListingAttribute(
            key: model, title: "Model", kind: .choice(.init(options: .loaded(dependsOn: [kind])))
        ),
        ListingAttribute(
            key: serial, title: "Frame number", kind: .text(length: 4...20, isMultiline: false),
            uses: [.entry, .details]
        ),
        ListingAttribute(key: available, title: "Available from", kind: .date(daysFromToday: nil)),
        ListingAttribute(
            key: sensor, title: "Sensor", kind: .number(bounds: 0...100, step: nil, measure: .custom(symbol: "MP")),
            uses: [.details]
        )
    ]

    /// A title of 5 to 60 characters, up to 500 characters of details, 1 to 8 photos, a price, and a locality.
    static let schema = ListingSchema(
        title: .init(length: 5...60),
        details: .init(length: 0...500),
        photos: 1...8,
        price: .init(bounds: 10...20_000),
        requiresLocality: true,
        attributes: attributes
    )

    static let category = ListingCategory(id: bicycles, title: "Bicycles", schema: schema)

    /// The attribute `key` of the schema.
    static func attribute(_ key: Key) -> ListingAttribute {
        guard let attribute = attributes.first(where: { $0.key == key }) else {
            preconditionFailure("No sample attribute \(key)")
        }
        return attribute
    }

    /// A road bicycle for 450 euros, with `photos`, posted ten days ago by ``seller``.
    static func bicycle(
        pricing: Listing.Pricing? = Listing.Pricing(amount: 450, currencyCode: "EUR"),
        photos: [Listing.Photo] = [
            Listing.Photo(id: .sample("photo-1"), url: URL(string: "https://photos.example/1.jpg")),
            Listing.Photo(id: .sample("photo-2"), url: URL(string: "https://photos.example/2.jpg"))
        ],
        placements: [Listing.Placement] = [],
        state: Listing.State = .live
    ) -> Listing {
        Listing(
            id: .sample("bike-1"),
            owner: seller,
            categoryID: bicycles,
            content: ListingContent(
                title: "Road bicycle, 56 cm frame",
                pricing: pricing,
                attributes: [kind: .choice(["road"]), frameSize: .number(56)],
                photos: photos,
                locality: Listing.Locality(name: "Riverside")
            ),
            state: state,
            postedDate: day(-10),
            modificationDate: day(-1),
            placements: placements
        )
    }
}

extension Text {
    /// The words this text shows in English, numbers written as English in India writes them, in a UTC calendar.
    ///
    /// It resolves the text through `Text._resolveText(in:)`, underscored SwiftUI API with no documentation, as
    /// NamusKitUI's tests do; an SDK that changes it stops only these assertions compiling.
    @MainActor
    var words: String {
        words(in: Locale(identifier: "en_IN"))
    }

    /// The words this text shows in `locale`, in a UTC Gregorian calendar.
    @MainActor
    func words(in locale: Locale) -> String {
        var environment = EnvironmentValues()
        environment.locale = locale
        environment.calendar = Calendar(identifier: .gregorian)
        environment.timeZone = .gmt
        return _resolveText(in: environment)
    }
}
