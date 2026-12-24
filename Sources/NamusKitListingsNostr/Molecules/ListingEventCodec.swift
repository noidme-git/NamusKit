import Foundation
import NamusKitListings
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr

/// A listing as the body of an area post over Nostr: the part of its event that is the listing's own, a classified
/// listing (NIP-99) by default, in the app's ``ListingEventFormat``, with labels from the app's moderators (NIP-32).
///
/// A listing is a replaceable post, so its event is addressable: the area's mapping writes the post's key as its `d`
/// tag, its place's cells as `g` tags, its category's path as `t` tags, its labels and its expiry (NIP-40), and the
/// codec writes the rest, in this order:
///
/// | Listing | Event |
/// |---|---|
/// | `content.title` | `["title", …]` |
/// | `postedDate` | `["published_at", <seconds>]` |
/// | `state` | `["status", …]`: `active` when live, `sold` when closed with a deal |
/// | `content.pricing` | `["price", amount, currency, period?]`, `["price_max", amount]`, `["negotiable", "true"]` |
/// | `content.locality` | `["location", name]` |
/// | each photo, cover first | `["image", url]` and `["imeta", "url …", "id …", "thumb …", "alt …"]` |
/// | `content.attributes` | `["spec", key, value…]`, by key, a choice's options each in a tag of its own |
/// | `content.details` | the content |
///
/// A listing paused, or closed without a deal, isn't a post: its owner withdraws it instead. The listing it reads
/// back is named by its key, live or sold, placed at the middle of its finest cell, in the deepest category of its
/// topics the catalogue has, and by the author its key is under `PersonKeys.npub`; its reader takes its address, owner,
/// dates and revision from the post.
///
/// Reading skips what it can't use: tags it doesn't know, images that aren't `https`, specs the category's schema
/// doesn't have or can't read, and events of another kind or in no category the catalogue has.
///
/// A relay that refuses a listing's event may name the field it refused, as `[rule@field]`: a tag's name, or
/// `content`. The service reports it as a problem with the listing's field that carries it: `title` the title;
/// `content` and `summary` the details; `price`, `price_max`, `negotiable` and the `l` labels of the price's bands the
/// price; `image` and `imeta` the photos; `location` and the `g` cells the locality; and `t` the category.
///
/// Pure value code: it doesn't log.
public struct ListingEventCodec: AreaEventCodec {
    /// The listing, as its owner publishes it.
    public typealias Body = Listing

    /// How the app writes its listings.
    public let format: ListingEventFormat

    /// The marketplace's catalogue: a listing is read in the deepest category of its topics the catalogue has.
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

    /// The format's kind, the one kind the codec writes and reads.
    public var kinds: Set<Event.Kind> {
        [format.kind]
    }

    /// The format's kind for a replaceable post, which a listing always is.
    ///
    /// - Throws: `AreaPostError.unsupported` for an ephemeral or a stored post.
    public func kind(for persistence: AreaPost<Listing>.Persistence) throws(AreaPostError) -> Event.Kind {
        guard case .replaceable = persistence else { throw .unsupported }
        return format.kind
    }

    /// The listing's details as the content, and its own tags, once it's checked.
    ///
    /// - Throws: `AreaPostError.unsupported` for a listing in a state that isn't published, as when it's paused;
    ///   `AreaPostError.invalid(field:)` naming `image` for a photo with no address yet, or `content` for details
    ///   longer than the format's ``ListingEventFormat/maximumContentLength``, or long enough that its event, signed,
    ///   could take more than the format's ``ListingEventFormat/maximumEventBytes`` when it would fit without them;
    ///   and `AreaPostError.tooLarge` when its event could take more than that even without its details, for its
    ///   photos and its other fields.
    public func encode(_ listing: Listing) throws(AreaPostError) -> (content: String, tags: [Event.Tag]) {
        let content = listing.content
        var tags: [Event.Tag] = [
            Event.Tag("title", [content.title]),
            Event.Tag("published_at", [TagText.seconds(listing.postedDate ?? listing.modificationDate)]),
            Event.Tag("status", [try Self.status(of: listing)])
        ]
        if let pricing = content.pricing {
            let period = pricing.period.map { [$0.rawValue] } ?? []
            tags.append(Event.Tag("price", [TagText.decimal(pricing.amount), pricing.currencyCode] + period))
            if let upper = pricing.upperAmount {
                tags.append(Event.Tag("price_max", [TagText.decimal(upper)]))
            }
            if pricing.isNegotiable {
                tags.append(Event.Tag("negotiable", ["true"]))
            }
        }
        if let name = content.locality?.name, !name.isEmpty {
            tags.append(Event.Tag("location", [name]))
        }
        tags += try Self.photoTags(content.photos)
        tags += Self.specTags(content.attributes)
        if let most = format.maximumContentLength, content.details.unicodeScalars.count > most {
            throw .invalid(field: "content")
        }
        guard Self.size(of: content.details, tags) <= format.maximumEventBytes else {
            // The details are what makes it too large when the event fits without them: the part to shorten.
            throw Self.size(of: "", tags) <= format.maximumEventBytes ? .invalid(field: "content") : .tooLarge
        }
        return (content.details, tags)
    }

    /// The address of the listing `id`; nil when it isn't the address of a listing in this format.
    public func address(of id: Listing.ID) -> Event.Address? {
        Event.Address(tagValue: id.rawValue).flatMap { $0.kind == format.kind ? $0 : nil }
    }

    /// The `status` a listing's owner publishes it with.
    private static func status(of listing: Listing) throws(AreaPostError) -> String {
        switch (listing.state, listing.closing?.outcome) {
        case (.live, _): "active"
        case (.closed, .completed): "sold"
        default: throw .unsupported
        }
    }

    /// Each photo's address, and what the kit keeps of it beside: its identifier, its thumbnail and its caption.
    private static func photoTags(_ photos: [Listing.Photo]) throws(AreaPostError) -> [Event.Tag] {
        var tags: [Event.Tag] = []
        for photo in photos {
            guard let url = photo.url?.absoluteString else { throw .invalid(field: "image") }
            let thumbnail = photo.thumbnailURL.map { ["thumb \($0.absoluteString)"] } ?? []
            let caption = photo.caption.map { ["alt \($0)"] } ?? []
            tags.append(Event.Tag("image", [url]))
            tags.append(Event.Tag("imeta", ["url \(url)", "id \(photo.id.rawValue)"] + thumbnail + caption))
        }
        return tags
    }

    /// The attributes' values, by key: one tag for each, and for a choice one for each option chosen, in order.
    private static func specTags(_ attributes: [ListingAttribute.Key: AttributeValue]) -> [Event.Tag] {
        attributes.sorted { $0.key.rawValue < $1.key.rawValue }.flatMap { key, value in
            TagText.values(of: value).map { Event.Tag("spec", [key.rawValue] + $0) }
        }
    }

    /// How many bytes an event with `content` and `tags` could take as JSON once the area's mapping adds its tags and
    /// it's signed: theirs as JSON, and ``eventRoom``.
    private static func size(of content: String, _ tags: [Event.Tag]) -> Int {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let json = (try? encoder.encode(OwnPart(content: content, tags: tags.map(\.fields))))?.count ?? .max
        return json > .max - eventRoom ? .max : json + eventRoom
    }

    /// The most bytes the rest of a listing's event takes: its ID, author, date, kind and signature, and the tags the
    /// area's mapping writes around the codec's own, its key, cells, topics, labels and expiry.
    static let eventRoom = 2_048

    /// The part of an event the codec writes, as JSON measures it.
    private struct OwnPart: Encodable {
        let content: String
        let tags: [[String]]
    }
}

// MARK: The fields relays name

extension ListingEventCodec {
    /// The field of a listing that a field of its event carries, as a relay's rule names the event's field (a tag's
    /// name, or `content`) and as `AreaListingService` names a listing's: nil for one a person doesn't fill in, such
    /// as its key, its expiry or an attribute's spec.
    ///
    /// | The event's | The listing's |
    /// |---|---|
    /// | `title` | `title` |
    /// | `content`, `summary` | `details` |
    /// | `price`, `price_max`, `negotiable`, and the labels `l` of its price's bands | `price` |
    /// | `image`, `imeta` | `photos` |
    /// | `location`, and the cells `g` | `locality` |
    /// | `t` | `category` |
    static func listingField(carriedBy field: String) -> String? {
        switch field {
        case "title": "title"
        case "content", "summary": "details"
        case "price", "price_max", "negotiable", "l": "price"
        case "image", "imeta": "photos"
        case "location", "g": "locality"
        case "t": "category"
        default: nil
        }
    }
}
