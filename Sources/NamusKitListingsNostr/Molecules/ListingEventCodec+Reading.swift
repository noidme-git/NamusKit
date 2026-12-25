import CryptoKit
import Foundation
import NamusKitListings
import NamusKitNostr
import NamusKitPlaces
import NamusKitWire

extension ListingEventCodec {
    /// The listing `event` carries, as its owner last wrote it; nil when it isn't one this codec reads: of another
    /// kind, with no key, or in no category the catalogue has.
    ///
    /// It's named by its key, the event's `d` tag, owned by the person its author is under `PersonKeys.npub`, dated as
    /// the event, live or sold, and with no revision: the post's address, author, date and ID say those to a reader.
    /// Its expiry is read but not checked, since only the reader knows the time to check it at.
    public func decode(_ event: Event) -> Listing? {
        guard kinds.contains(event.kind), let id = event.identifier.flatMap(Listing.ID.init(rawValue:)),
              let owner = PersonKeys.npub.person(for: event.author),
              let categoryID = category(of: event) else {
            return nil
        }
        let isSold = event.tags(named: "status").first?.value == "sold"
        return Listing(
            id: id,
            owner: owner,
            categoryID: categoryID,
            content: ListingContent(
                title: event.tags(named: "title").first?.value ?? "",
                details: event.content,
                pricing: Self.pricing(of: event),
                attributes: attributes(of: event, in: categoryID),
                photos: Self.photos(of: event),
                locality: Self.locality(of: event)
            ),
            state: isSold ? .closed : .live,
            postedDate: event.tags(named: "published_at").first?.value.flatMap(TagText.date(seconds:))
                ?? event.createdAt,
            modificationDate: event.createdAt,
            expirationDate: event.tags(named: "expiration").first?.value.flatMap(TagText.date(seconds:)),
            closing: isSold ? Listing.Closing(outcome: .completed, closedDate: event.createdAt) : nil
        )
    }

    /// The deepest category among the event's topics that the catalogue has.
    private func category(of event: Event) -> ListingCategory.ID? {
        event.tags(named: "t").compactMap { $0.value.flatMap(ListingCategory.ID.init(rawValue:)) }
            .filter { categories[$0] != nil }
            .max { categories.path(to: $0).count < categories.path(to: $1).count }
    }

    /// The price: its amount, currency and period, its upper amount, and whether the owner takes offers.
    private static func pricing(of event: Event) -> Listing.Pricing? {
        guard let values = event.tags(named: "price").first?.values, values.count >= 2,
              let amount = TagText.decimal(values[0]), !values[1].isEmpty else {
            return nil
        }
        let period = values.count > 2 ? Listing.Pricing.Period(rawValue: values[2]) : nil
        return Listing.Pricing(
            amount: amount,
            upperAmount: event.tags(named: "price_max").first?.value.flatMap(TagText.decimal),
            currencyCode: values[1],
            period: period,
            isNegotiable: event.tags(named: "negotiable").first?.value == "true"
        )
    }

    /// The values of the category's attributes the event's specs carry, each read by the attribute's kind.
    private func attributes(
        of event: Event,
        in categoryID: ListingCategory.ID
    ) -> [ListingAttribute.Key: AttributeValue] {
        let specs = Dictionary(grouping: event.tags(named: "spec").filter { $0.values.count >= 2 }) { $0.values[0] }
        var attributes: [ListingAttribute.Key: AttributeValue] = [:]
        for attribute in categories[categoryID]?.schema?.attributes ?? [] {
            guard let tags = specs[attribute.key.rawValue],
                  let value = TagText.value(tags.map { Array($0.values.dropFirst()) }, as: attribute.kind) else {
                continue
            }
            attributes[attribute.key] = value
        }
        return attributes
    }

    /// The photos: each `https` image once, in order, with the identifier, thumbnail and caption its `imeta` keeps, or
    /// an identifier made from its address for a listing another app wrote.
    private static func photos(of event: Event) -> [Listing.Photo] {
        var metadata: [String: [String: String]] = [:]
        for tag in event.tags(named: "imeta") {
            let fields = Dictionary(tag.values.compactMap(Self.field), uniquingKeysWith: { first, _ in first })
            if let url = fields["url"], metadata[url] == nil {
                metadata[url] = fields
            }
        }
        var seen: Set<String> = []
        return event.tags(named: "image").compactMap { tag in
            guard let text = tag.value, seen.insert(text).inserted, let url = secureURL(text) else { return nil }
            let fields = metadata[text] ?? [:]
            let id = fields["id"].flatMap(Listing.Photo.ID.init(rawValue:))
                ?? Listing.Photo.ID(rawValue: Hex.encode(SHA256.hash(data: Data(text.utf8))))
            return id.map {
                Listing.Photo(
                    id: $0, url: url, thumbnailURL: fields["thumb"].flatMap(secureURL), caption: fields["alt"]
                )
            }
        }
    }

    /// The `https` address `text` names; nil for any other.
    private static func secureURL(_ text: String) -> URL? {
        guard let url = URL(string: text), url.scheme == "https", url.host() != nil else { return nil }
        return url
    }

    /// An `imeta` field's name and value: the text before its first space, and the rest.
    private static func field(_ text: String) -> (String, String)? {
        guard let space = text.firstIndex(of: " ") else { return nil }
        return (String(text[..<space]), String(text[text.index(after: space)...]))
    }

    /// The place: its name, and about where it is, the middle of the event's finest cell.
    private static func locality(of event: Event) -> Listing.Locality? {
        let name = event.tags(named: "location").first?.value
        let cell = event.tags(named: "g").compactMap { $0.value.flatMap(Geohash.init(rawValue:)) }
            .max { $0.length < $1.length }
        guard name != nil || cell != nil else { return nil }
        return Listing.Locality(name: name ?? "", coordinate: cell?.center)
    }
}
