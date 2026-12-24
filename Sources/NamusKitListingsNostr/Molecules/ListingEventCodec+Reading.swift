import CryptoKit
import Foundation
import NamusKitListings
import NamusKitNostr
import NamusKitPlaces
import NamusKitWire

extension ListingEventCodec {
    /// The listing `event` publishes, as its owner last wrote it; nil when it isn't one this codec reads: of another
    /// kind, or in no category the catalogue has.
    ///
    /// Its state is what the owner published, before time and the moderators: see ``Listing/state(at:lifecycle:)``
    /// for its expiry, and ``decision(from:)`` for the moderators' labels.
    public func listing(from event: Event) -> Listing? {
        guard event.kind == format.kind, let address = event.address,
              let id = Listing.ID(rawValue: address.tagValue),
              let categoryID = category(of: event) else {
            return nil
        }
        let (state, closing) = Self.state(of: event)
        let pricing = pricing(of: event)
        return Listing(
            id: id,
            owner: Self.person(event.author),
            categoryID: categoryID,
            content: ListingContent(
                title: event.tags(named: "title").first?.value ?? "",
                details: event.content,
                pricing: pricing,
                attributes: attributes(of: event, in: categoryID),
                photos: Self.photos(of: event),
                locality: Self.locality(of: event)
            ),
            state: state,
            postedDate: event.tags(named: "published_at").first?.value.flatMap(TagText.date(seconds:))
                ?? event.createdAt,
            modificationDate: event.createdAt,
            expirationDate: event.tags(named: "expiration").first?.value.flatMap(TagText.date(seconds:)),
            closing: closing,
            revision: TagText.seconds(event.createdAt)
        )
    }

    /// The deepest category among the event's topics that the catalogue has.
    private func category(of event: Event) -> ListingCategory.ID? {
        event.tags(named: "t").compactMap { $0.value.flatMap(ListingCategory.ID.init(rawValue:)) }
            .filter { categories[$0] != nil }
            .max { categories.path(to: $0).count < categories.path(to: $1).count }
    }

    /// The state the event's `status` gives, and how a closed listing closed, at the event's date.
    private static func state(of event: Event) -> (Listing.State, Listing.Closing?) {
        switch event.tags(named: "status").first?.value {
        case "paused": (.paused, nil)
        case "sold": (.closed, Listing.Closing(outcome: .completed, closedDate: event.createdAt))
        case "closed": (.closed, Listing.Closing(outcome: .withdrawn, closedDate: event.createdAt))
        default: (.live, nil)
        }
    }

    /// The price: its amount, currency and period, its upper amount, and whether the owner takes offers.
    private func pricing(of event: Event) -> Listing.Pricing? {
        guard let values = event.tags(named: "price").first?.values, values.count >= 2,
              let amount = TagText.decimal(values[0]), !values[1].isEmpty else {
            return nil
        }
        let period = values.count > 2 ? Listing.Pricing.Period(rawValue: values[2]) : nil
        let isNegotiable = event.tags(named: "l").contains { $0.values == ["negotiable", format.labelNamespace] }
        return Listing.Pricing(
            amount: amount,
            upperAmount: event.tags(named: "price_max").first?.value.flatMap(TagText.decimal),
            currencyCode: values[1],
            period: period,
            isNegotiable: isNegotiable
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

    /// The photos: each `https` image once, in order, with the identifier and caption its `imeta` keeps, or an
    /// identifier made from its address for a listing another app wrote.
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
            guard let text = tag.value, seen.insert(text).inserted,
                  let url = URL(string: text), url.scheme == "https", url.host() != nil else {
                return nil
            }
            let fields = metadata[text] ?? [:]
            let id = fields["id"].flatMap(Listing.Photo.ID.init(rawValue:))
                ?? Listing.Photo.ID(rawValue: Hex.encode(SHA256.hash(data: Data(text.utf8))))
            return id.map { Listing.Photo(id: $0, url: url, caption: fields["alt"]) }
        }
    }

    /// An `imeta` field's name and value: the text before its first space, and the rest.
    private static func field(_ text: String) -> (String, String)? {
        guard let space = text.firstIndex(of: " ") else { return nil }
        return (String(text[..<space]), String(text[text.index(after: space)...]))
    }

    /// The place: its name, and about where it is, the middle of the event's smallest cell.
    private static func locality(of event: Event) -> Listing.Locality? {
        let name = event.tags(named: "location").first?.value
        let cell = event.tags(named: "g").compactMap { $0.value.flatMap(Geohash.init(rawValue:)) }
            .max { $0.length < $1.length }
        guard name != nil || cell != nil else { return nil }
        return Listing.Locality(name: name ?? "", coordinate: cell?.center)
    }
}
