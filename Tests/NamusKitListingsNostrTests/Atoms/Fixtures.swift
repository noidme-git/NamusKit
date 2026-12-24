import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitNostr
import NamusKitPlaces
import NamusKitTesting

extension RawRepresentable where RawValue == String {
    /// The value whose text is `text`, for samples whose text is known to pass the type's check.
    static func sample(_ text: String) -> Self {
        guard let value = Self(rawValue: text) else {
            preconditionFailure("\(Self.self) refuses the sample text \(text)")
        }
        return value
    }
}

/// Invented, neutral sample data: a bicycle for sale in a town square, priced in euros, around one fixed moment.
enum Samples {
    /// The seller's key.
    static let seller = PrivateKey(testSeed: "seller")
    /// A buyer's key.
    static let buyer = PrivateKey(testSeed: "buyer")
    /// A moderator's key.
    static let moderator = PrivateKey(testSeed: "moderator")

    /// The moment the samples are set around: 15 January 2027, 08:00 UTC.
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// The SHA-256 of "hello": a blob's address.
    static let blobHash = "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"
    /// A photo's address on a photo host.
    static let photoURL = URL(string: "https://media.example.com/\(blobHash)")!

    /// A landmark: a town square, whose geohash at lengths 3, 4 and 5 is "u28", "u281" and "u281z".
    static let square = Coordinate(latitude: 48.137, longitude: 11.575)!

    static let vehicles = ListingCategory.ID.sample("vehicles")
    static let bicycles = ListingCategory.ID.sample("bicycles")
    static let model = ListingAttribute.Key.sample("model")
    static let frameSize = ListingAttribute.Key.sample("frame-size")
    static let deposit = ListingAttribute.Key.sample("deposit")
    static let colours = ListingAttribute.Key.sample("colours")
    static let serviced = ListingAttribute.Key.sample("serviced")
    static let availableFrom = ListingAttribute.Key.sample("available-from")

    /// Vehicles, and bicycles under them, whose schema has an attribute of every kind.
    static func categories() throws -> CategoryTree {
        let colourOptions = ["red", "blue"].map { ListingAttribute.Option(id: $0, title: $0) }
        return try CategoryTree([
            ListingCategory(id: vehicles, title: "Vehicles"),
            ListingCategory(id: bicycles, parentID: vehicles, title: "Bicycles", schema: ListingSchema(attributes: [
                ListingAttribute(key: model, title: "Model", kind: .text(length: 1...50, isMultiline: false)),
                ListingAttribute(
                    key: frameSize,
                    title: "Frame size",
                    kind: .number(bounds: nil, step: nil, measure: .length(.centimeters))
                ),
                ListingAttribute(key: deposit, title: "Deposit", kind: .money(bounds: nil, period: nil)),
                ListingAttribute(
                    key: colours,
                    title: "Colours",
                    kind: .choice(.init(options: .listed(colourOptions), allowsMultiple: true))
                ),
                ListingAttribute(key: serviced, title: "Serviced", kind: .flag),
                ListingAttribute(key: availableFrom, title: "Available from", kind: .date(daysFromToday: nil))
            ]))
        ])
    }

    /// What the seller writes about a road bicycle for 450 euros, open to offers, with one photo, in the town square.
    static func content(details: String = "Serviced last spring.") -> ListingContent {
        ListingContent(
            title: "Road bicycle",
            details: details,
            pricing: Listing.Pricing(amount: 450, currencyCode: "EUR", isNegotiable: true),
            attributes: [frameSize: .number(56)],
            photos: [Listing.Photo(id: .sample("photo-1"), url: photoURL, caption: "The bicycle from the side")],
            locality: Listing.Locality(name: "Old Town", coordinate: square)
        )
    }

    /// The person a key is, as NamusKitNostr's neutral mapping names them: the key's `npub`.
    static func person(_ key: PrivateKey) -> PersonID {
        guard let person = PersonKeys.npub.person(for: key.publicKey) else {
            preconditionFailure("Every key's npub is a person's identifier.")
        }
        return person
    }

    /// The seller, as the listings name their owner.
    static var sellerID: PersonID {
        person(seller)
    }

    /// The change that creates the seller's listing.
    static let write = ListingWrite.ID.sample("write-1")

    /// The key of the listing the change "write-1" creates: the first 16 bytes of the change's SHA-256 in lower-case
    /// base32, unpadded, worked out by hand.
    static let postKey = "7xyizevta3qdjxnh7kx723iacm"

    /// The identifier of the seller's listing the change "write-1" creates: its address.
    static var listingID: Listing.ID {
        .sample("30402:\(seller.publicKey.hexEncodedString()):\(postKey)")
    }

    /// The seller's bicycle as its owner publishes it, the body of its post: named by its key, live, posted now for
    /// 30 days, with no revision, which its post gives.
    static func listing(
        content: ListingContent = content(),
        state: Listing.State = .live,
        closing: Listing.Closing? = nil
    ) -> Listing {
        Listing(
            id: .sample(postKey),
            owner: sellerID,
            categoryID: bicycles,
            content: content,
            state: state,
            postedDate: now,
            modificationDate: now,
            expirationDate: now.addingTimeInterval(30 * 86_400),
            closing: closing
        )
    }
}
