import Foundation
import NamusKitListings
import Testing

/// What a change on its way to the backend is about, so a screen shows it beside that thing.
struct ListingWriteTests {
    /// Every request a change can make, each with what it's about.
    static let requests: [(request: ListingWrite.Request, target: ListingWrite.Target)] = {
        let draft = ListingDraft.ID.sample("draft-1")
        let listing = Listing.ID.sample("bike-1")
        let offer = ListingOffer.ID.sample("offer-1")
        let search = SavedSearch(
            id: .sample("search-1"), name: "Bicycles", query: ListingQuery(), creationDate: Samples.now
        )
        let content = Samples.bicycle().content
        let closing = Listing.Closing(outcome: .completed, counterparty: Samples.buyer, closedDate: Samples.now)
        let photo = Listing.Photo(id: .sample("photo-1"), url: URL(string: "https://photos.example/1.jpg"))
        return [
            (.create(draft, in: Samples.bicycles, content), .draft(draft)),
            (.update(listing, in: Samples.bicycles, content, baseRevision: "7", draft: draft), .listing(listing)),
            (.update(listing, in: Samples.bicycles, content, baseRevision: nil, draft: draft), .listing(listing)),
            (.move(.close, listing, closing: closing), .listing(listing)),
            (.move(.pause, listing, closing: nil), .listing(listing)),
            (.delete(listing), .listing(listing)),
            (.offer(.make(offer, listing: listing, amount: 400, currencyCode: "EUR")), .offer(offer)),
            (.offer(.respond(offer, .counter(420))), .offer(offer)),
            (.saveSearch(search), .savedSearch(search.id)),
            (.deleteSearch(search.id), .savedSearch(search.id)),
            (.viewSearch(search.id, at: Samples.now), .savedSearch(search.id)),
            (.setSaved(true, for: listing), .listing(listing)),
            (.setSaved(false, for: listing), .listing(listing)),
            (.uploadPhoto(photo.id), .photo(photo.id)),
            (.deletePhoto(photo), .photo(photo.id))
        ]
    }()

    @Test("A change is about the draft, listing, offer, saved search or photo its request names")
    func target() {
        for (request, target) in Self.requests {
            let write = ListingWrite(request: request, creationDate: Samples.now)
            #expect(write.target == target)
        }
    }

    @Test("Every request and what it's about come back from their coded form as they were")
    func requestsAndTargetsRoundTrip() throws {
        for (request, target) in Self.requests {
            #expect(try CodableTests.roundTrip(request) == request)
            #expect(try CodableTests.roundTrip(target) == target)
        }
    }

    @Test("A report of a listing is no change any more: neither its request nor what it's about decodes")
    func reportIsNoChange() {
        let request = Data(#"{"report":{"_0":{"listingID":"bike-1","reasonID":"scam","details":"Spam"}}}"#.utf8)
        let target = Data(#"{"report":{"_0":"bike-1"}}"#.utf8)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(ListingWrite.Request.self, from: request) }
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(ListingWrite.Target.self, from: target) }
    }

    @Test("A new change waits to be sent, under a key of its own")
    func newChangeWaits() {
        let first = ListingWrite(request: .delete(.sample("bike-1")), creationDate: Samples.now)
        let second = ListingWrite(request: .delete(.sample("bike-1")), creationDate: Samples.now)
        #expect(first.state == .waiting)
        #expect(first.id != second.id)
    }
}
