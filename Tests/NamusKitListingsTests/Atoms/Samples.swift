import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitPlaces

extension RawRepresentable where RawValue == String {
    /// The value whose text is `text`, for samples whose text is known to pass the type's check.
    static func sample(_ text: String) -> Self {
        guard let value = Self(rawValue: text) else {
            preconditionFailure("\(Self.self) refuses the sample text \(text)")
        }
        return value
    }
}

/// Invented, neutral sample data: a bicycle for sale between "seller-1" and "buyer-1", priced in euros, on dates
/// around one fixed moment.
enum Samples {
    /// The owner of the sample listing.
    static let seller = PersonID.sample("seller-1")
    /// A person looking to buy it.
    static let buyer = PersonID.sample("buyer-1")
    /// A second person looking to buy it.
    static let otherBuyer = PersonID.sample("buyer-2")
    /// Someone with no part in it.
    static let stranger = PersonID.sample("passer-by-1")

    /// The moment the samples are set around: 15 January 2027, 08:00 UTC.
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// The moment `days` days after ``now``, or before it for a negative count.
    static func day(_ days: Int) -> Date {
        now.addingTimeInterval(Double(days) * 86_400)
    }

    /// The moment `hours` hours after ``now``, or before it for a negative count.
    static func hour(_ hours: Int) -> Date {
        now.addingTimeInterval(Double(hours) * 3_600)
    }

    /// The category of bicycles.
    static let bicycles = ListingCategory.ID.sample("bicycles")
    /// A bicycle's frame size, in centimetres.
    static let frameSize = ListingAttribute.Key.sample("frame-size")

    /// A road bicycle for 450 euros, negotiable unless `isNegotiable` is false, with two photos, posted ten days ago
    /// by ``seller``.
    static func bicycle(
        state: Listing.State = .live,
        expirationDate: Date? = nil,
        placements: [Listing.Placement] = [],
        isNegotiable: Bool = true,
        moderation: ModerationDecision? = nil
    ) -> Listing {
        Listing(
            id: .sample("bike-1"),
            owner: seller,
            categoryID: bicycles,
            content: ListingContent(
                title: "Road bicycle, 56 cm frame",
                details: "Serviced last spring; new tyres.",
                pricing: Listing.Pricing(amount: 450, currencyCode: "EUR", isNegotiable: isNegotiable),
                attributes: [frameSize: .number(56)],
                photos: [
                    Listing.Photo(id: .sample("photo-1"), url: URL(string: "https://photos.example/1.jpg")),
                    Listing.Photo(id: .sample("photo-2"), url: URL(string: "https://photos.example/2.jpg"))
                ],
                locality: Listing.Locality(name: "Riverside", regionCode: "region-7")
            ),
            state: state,
            postedDate: day(-10),
            modificationDate: day(-1),
            expirationDate: expirationDate,
            moderation: moderation,
            placements: placements
        )
    }

    /// A placement of the kind "top", paid unless `isPaid` is false, active from yesterday until `endDate`.
    static func placement(
        isPaid: Bool = true,
        state: Listing.Placement.State = .active,
        startDate: Date = day(-1),
        endDate: Date? = nil
    ) -> Listing.Placement {
        Listing.Placement(
            id: .sample("placement-1"),
            kind: .sample("top"),
            isPaid: isPaid,
            state: state,
            startDate: startDate,
            endDate: endDate
        )
    }
}
