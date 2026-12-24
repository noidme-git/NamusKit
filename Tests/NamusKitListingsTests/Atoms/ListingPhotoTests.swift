import Foundation
import NamusKitListings
import Testing

/// A photo may carry the address of a smaller copy for grids, which is kept with it, and photos kept before it
/// could still read back.
struct ListingPhotoTests {
    static let url = URL(string: "https://photos.example/1.jpg")
    static let thumbnailURL = URL(string: "https://photos.example/1-small.jpg")

    @Test("A photo has no smaller copy unless it's given one")
    func noThumbnailByDefault() {
        #expect(Listing.Photo(id: .sample("photo-1"), url: Self.url).thumbnailURL == nil)
    }

    @Test("A photo's smaller copy goes into its encoding and comes back")
    func roundTrip() throws {
        let photo = Listing.Photo(
            id: .sample("photo-1"), url: Self.url, thumbnailURL: Self.thumbnailURL, caption: "The frame"
        )
        let decoded = try JSONDecoder().decode(Listing.Photo.self, from: JSONEncoder().encode(photo))
        #expect(decoded == photo)
        #expect(decoded.thumbnailURL == Self.thumbnailURL)
    }

    @Test("A photo encoded before smaller copies reads back with none")
    func encodingWithoutAThumbnail() throws {
        let old = Data(#"{"id":"photo-1","url":"https:\/\/photos.example\/1.jpg","caption":"The frame"}"#.utf8)
        let photo = try JSONDecoder().decode(Listing.Photo.self, from: old)
        #expect(photo == Listing.Photo(id: .sample("photo-1"), url: Self.url, caption: "The frame"))
        #expect(photo.thumbnailURL == nil)
    }
}
