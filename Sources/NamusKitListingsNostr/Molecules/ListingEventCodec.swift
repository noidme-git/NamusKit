import CryptoKit
import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitNostr
import NamusKitPlaces
import NamusKitWire

/// Writes a listing as a Nostr event, and reads one back: a classified listing (NIP-99) by default, in the app's
/// ``ListingEventFormat``, with labels from the app's moderators (NIP-32).
///
/// A listing is an addressable event its owner replaces, so its identifier is the event's address,
/// `<kind>:<owner's key>:<d>`, and its owner is the event's author, as a `PersonID` holding the key in hex. What a
/// listing holds goes into these tags, in this order:
///
/// | Listing | Tag |
/// |---|---|
/// | the identifier's last part | `["d", …]` |
/// | `content.title` | `["title", …]` |
/// | `postedDate` | `["published_at", <seconds>]` |
/// | `state` | `["status", …]`: `active` when live, `paused`, `sold` when closed with a deal, `closed` when withdrawn |
/// | `content.pricing` | `["price", amount, currency, period?]`, `["price_max", amount]`, and the label `negotiable` |
/// | `categoryID` | one `["t", …]` for each category on its path, from the top |
/// | `content.locality` | `["location", name]`, and `["g", cell]` at each of the format's lengths from its coordinate |
/// | each photo, cover first | `["image", url]` and `["imeta", "url …", "id …", "alt …"]` |
/// | `content.attributes` | `["spec", key, value…]`, by key, a choice's options each in a tag of its own |
/// | `expirationDate` | `["expiration", <seconds>]` (NIP-40) |
///
/// The details are the event's content, its date is the listing's ``Listing/modificationDate``, and its revision is
/// that date in seconds: of two versions, relays keep the newer. A listing in review, expired, rejected or removed
/// isn't written by its owner: review is a relay's answer, and the moderators' decisions are labels of their own.
///
/// Reading skips what it can't use: tags it doesn't know, images that aren't `https`, specs the category's schema
/// doesn't have or can't read, and events of another kind or in no category the catalogue has.
///
/// Pure value code: it doesn't log.
public struct ListingEventCodec: Sendable {
    /// How the app writes its listings.
    public let format: ListingEventFormat

    /// The marketplace's catalogue: a listing is tagged with its category's path, and read in its deepest category.
    public let categories: CategoryTree

    /// Creates a codec.
    ///
    /// - Parameters:
    ///   - format: How the app writes its listings; NIP-99's classified listings by default.
    ///   - categories: The marketplace's catalogue.
    public init(format: ListingEventFormat = ListingEventFormat(), categories: CategoryTree) {
        self.format = format
        self.categories = categories
    }

    /// The identifier of the listing `author` makes with the change `key`: its address, whose `d` is the key's text,
    /// or a hash of it when that's too long for an address to fit 128 bytes. The same key makes the same listing, so
    /// a create sent again, even after a relaunch, replaces the first.
    public func listingID(for key: ListingWrite.ID, by author: PublicKey) -> Listing.ID {
        let longest = 128 - String(format.kind.rawValue).utf8.count - 66
        let identifier = key.rawValue.utf8.count <= longest
            ? key.rawValue
            : Hex.encode(SHA256.hash(data: Data(key.rawValue.utf8)).prefix(20))
        guard let address = Event.Address(kind: format.kind, author: author, identifier: identifier),
              let id = Listing.ID(rawValue: address.tagValue) else {
            preconditionFailure("A listing's address always fits its identifier.")
        }
        return id
    }

    /// The address of the listing `id`; nil when it isn't the address of a listing in this format.
    public func address(of id: Listing.ID) -> Event.Address? {
        Event.Address(tagValue: id.rawValue).flatMap { $0.kind == format.kind ? $0 : nil }
    }

    /// The event that publishes `listing`, ready to sign by its owner, once it's checked.
    ///
    /// - Throws: ``ListingsError/notAllowed`` when the listing's identifier isn't its owner's address in this format,
    ///   or its state isn't one its owner publishes: live, paused or closed;
    ///   ``ListingsError/invalid(_:)`` when its category isn't in the catalogue, or a photo has no address yet; and
    ///   ``ListingsError/limitReached`` when the event, signed, would take more than the format's
    ///   ``ListingEventFormat/maximumEventBytes``.
    public func event(for listing: Listing) throws(ListingsError) -> UnsignedEvent {
        guard let address = address(of: listing.id), listing.owner == Self.person(address.author) else {
            throw .notAllowed
        }
        let status = try Self.status(of: listing)
        guard categories[listing.categoryID] != nil else {
            throw .invalid([ListingProblem(.category, .notAnOption)])
        }
        let content = listing.content
        var tags: [Event.Tag] = [
            .identifier(address.identifier),
            Event.Tag("title", [content.title]),
            Event.Tag("published_at", [TagText.seconds(listing.postedDate ?? listing.modificationDate)]),
            Event.Tag("status", [status])
        ]
        if let pricing = content.pricing {
            let period = pricing.period.map { [$0.rawValue] } ?? []
            tags.append(Event.Tag("price", [TagText.decimal(pricing.amount), pricing.currencyCode] + period))
            if let upper = pricing.upperAmount {
                tags.append(Event.Tag("price_max", [TagText.decimal(upper)]))
            }
        }
        tags += categories.path(to: listing.categoryID).map { Event.Tag("t", [$0.id.rawValue]) }
        tags += localityTags(content.locality)
        tags += try photoTags(content.photos)
        tags += Self.specTags(content.attributes)
        if content.pricing?.isNegotiable == true {
            tags += [.labelNamespace(format.labelNamespace), .label(negotiable)]
        }
        if let expirationDate = listing.expirationDate {
            tags.append(.expiration(expirationDate))
        }
        let event = UnsignedEvent(
            author: address.author,
            kind: format.kind,
            tags: tags,
            content: content.details,
            createdAt: listing.modificationDate
        )
        guard Self.signedSize(of: event) <= format.maximumEventBytes else { throw .limitReached }
        return event
    }

    /// The label a listing carries about itself when its owner takes offers: "negotiable" in the format's
    /// ``ListingEventFormat/labelNamespace``.
    var negotiable: LabelEvent.Label {
        LabelEvent.Label(namespace: format.labelNamespace, value: "negotiable")
    }

    /// The person who owns the key, as the kit names people: the key in lowercase hex.
    static func person(_ key: PublicKey) -> PersonID {
        guard let person = PersonID(rawValue: key.hexEncodedString()) else {
            preconditionFailure("A key's hex is never empty.")
        }
        return person
    }

    /// The `status` a listing's owner publishes it with.
    private static func status(of listing: Listing) throws(ListingsError) -> String {
        switch (listing.state, listing.closing?.outcome) {
        case (.live, _): "active"
        case (.paused, _): "paused"
        case (.closed, .withdrawn): "closed"
        case (.closed, _): "sold"
        case (.draft, _), (.inReview, _), (.expired, _), (.rejected, _), (.removed, _): throw .notAllowed
        }
    }

    /// The place's name, and its cells at the format's lengths.
    private func localityTags(_ locality: Listing.Locality?) -> [Event.Tag] {
        guard let locality else { return [] }
        var tags = locality.name.isEmpty ? [] : [Event.Tag("location", [locality.name])]
        if let coordinate = locality.coordinate {
            let lengths = format.geohashLengths
            tags += Geohash(coordinate, length: lengths.upperBound).chain(lengths: lengths).map {
                Event.Tag("g", [$0.rawValue])
            }
        }
        return tags
    }

    /// Each photo's address, and what the kit keeps of it beside: its identifier and its caption.
    private func photoTags(_ photos: [Listing.Photo]) throws(ListingsError) -> [Event.Tag] {
        var tags: [Event.Tag] = []
        for photo in photos {
            guard let url = photo.url?.absoluteString else { throw .invalid([ListingProblem(.photos, .missing)]) }
            let caption = photo.caption.map { ["alt \($0)"] } ?? []
            tags.append(Event.Tag("image", [url]))
            tags.append(Event.Tag("imeta", ["url \(url)", "id \(photo.id.rawValue)"] + caption))
        }
        return tags
    }

    /// The attributes' values, by key: one tag for each, and for a choice one for each option chosen, in order.
    private static func specTags(_ attributes: [ListingAttribute.Key: AttributeValue]) -> [Event.Tag] {
        attributes.sorted { $0.key.rawValue < $1.key.rawValue }.flatMap { key, value in
            TagText.values(of: value).map { Event.Tag("spec", [key.rawValue] + $0) }
        }
    }

    /// How many bytes `event` takes as JSON once signed: its JSON with its ID, and room for its signature.
    private static func signedSize(of event: UnsignedEvent) -> Int {
        let json = (try? JSONEncoder().encode(event))?.count ?? .max
        return json > .max - signatureRoom ? .max : json + signatureRoom
    }

    /// What a signature adds to an event's JSON: `,"sig":"<128 hex digits>"`.
    private static let signatureRoom = 136
}
