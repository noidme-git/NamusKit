import NamusKitListings
import NamusKitPlaces

/// The area a listing service posts in, with the field a refusal names read as a listing's: the area names the
/// event's field it found a problem in, a tag's name or `content`, as a relay's rule does (`[content.phone@content]`),
/// and ``ListingEventCodec`` says which of a listing's fields that carries, so the service tells the person which part
/// of their listing to change. A field that carries no part a person fills in, such as the listing's key, is named by
/// none.
struct ListingAreaPosts<Area: AreaPostService<Listing>>: AreaPostService {
    typealias Body = Listing

    let area: Area

    func updates(
        in cover: AreaCover,
        matching query: AreaPostQuery
    ) async throws(AreaPostError) -> AsyncStream<AreaPost<Listing>.Update> {
        try await area.updates(in: cover, matching: query)
    }

    func page(
        in cover: AreaCover,
        matching query: AreaPostQuery,
        after cursor: AreaPost<Listing>.Page.Cursor?
    ) async throws(AreaPostError) -> AreaPost<Listing>.Page {
        try await area.page(in: cover, matching: query, after: cursor)
    }

    func posts(_ targets: Set<AreaPost<Listing>.Target>) async throws(AreaPostError) -> [AreaPost<Listing>] {
        try await area.posts(targets)
    }

    func publish(
        _ draft: AreaPost<Listing>.Draft,
        key: AreaPost<Listing>.WriteKey
    ) async throws(AreaPostError) -> AreaPost<Listing>.Publication {
        do throws(AreaPostError) {
            return try await area.publish(draft, key: key)
        } catch .invalid(let field?) {
            throw .invalid(field: ListingEventCodec.listingField(carriedBy: field))
        }
    }

    func withdraw(
        _ targets: Set<AreaPost<Listing>.Target>,
        key: AreaPost<Listing>.WriteKey
    ) async throws(AreaPostError) {
        try await area.withdraw(targets, key: key)
    }
}
