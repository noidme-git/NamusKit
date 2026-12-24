import Foundation
import NamusKitListings
import NamusKitListingsNostr
import NamusKitNostr
import Testing

/// A listing's share link: its address as an `naddr` (NIP-19) with the app's relay as a hint, read back to the same
/// listing however the link was written, with only `wss` hints. The listing a link gives back is named by its address,
/// `30402:<owner's key in hex>:<key>`, the identifier a conversation about the listing names as its subject, so a
/// chat opened from a link files with one opened from the listing itself.
struct ListingShareLinkTests {
    /// The app's relay.
    static let relay = URL(string: "wss://relay.example.com")!

    /// The address of the seller's listing of the key `identifier`, the one the change "write-1" makes by default.
    static func address(identifier: String = Samples.postKey) throws -> Event.Address {
        try #require(Event.Address(kind: .classifiedListing, author: Samples.seller.publicKey, identifier: identifier))
    }

    @Test func naddrRoundTrips() throws {
        let link = try #require(ListingShareLink(Samples.listingID, relays: [Self.relay]))

        #expect(try NostrEntity(bech32: link.naddr) == .address(try Self.address(), relays: [Self.relay]))
        let opened = try #require(ListingShareLink(naddr: link.naddr))
        #expect(opened == link)
        #expect(opened.listingID == Samples.listingID)
        #expect(opened.relays == [Self.relay])
        #expect(ListingShareLink(naddr: link.naddr.uppercased()) == link)
    }

    @Test func aHintThatIsntWSSIsDropped() throws {
        let plain = URL(string: "ws://relay.example.com")!
        let web = URL(string: "https://relay.example.com")!

        let link = try #require(ListingShareLink(Samples.listingID, relays: [plain, web, Self.relay]))
        #expect(link.relays == [Self.relay])
        #expect(try NostrEntity(bech32: link.naddr) == .address(try Self.address(), relays: [Self.relay]))

        let writtenElsewhere = try NostrEntity.address(try Self.address(), relays: [plain, Self.relay]).bech32
        let opened = try #require(ListingShareLink(naddr: writtenElsewhere))
        #expect(opened.relays == [Self.relay])
        #expect(opened.naddr == link.naddr)
    }

    @Test func subjectIsTheAddress() throws {
        let withoutHints = try NostrEntity.address(try Self.address()).bech32

        let opened = try #require(ListingShareLink(naddr: withoutHints))
        #expect(opened.listingID == Samples.listingID)
        #expect(opened.relays.isEmpty)
    }

    @Test func addressFitsSubjectLimit() throws {
        let link = try #require(ListingShareLink(Samples.listingID, relays: [Self.relay]))
        #expect(link.listingID.rawValue.utf8.count == 97)

        let longest = try NostrEntity.address(try Self.address(identifier: String(repeating: "k", count: 57))).bech32
        #expect(try #require(ListingShareLink(naddr: longest)).listingID.rawValue.utf8.count == 128)
        let tooLong = try NostrEntity.address(try Self.address(identifier: String(repeating: "k", count: 58))).bech32
        #expect(ListingShareLink(naddr: tooLong) == nil)
    }

    @Test func aLinkToSomethingElseNamesNoListing() throws {
        let article = try #require(
            Event.Address(kind: Event.Kind(rawValue: 30_023), author: Samples.seller.publicKey, identifier: "notes")
        )
        #expect(ListingShareLink(naddr: try NostrEntity.address(article).bech32) == nil)
        #expect(ListingShareLink(naddr: try NostrEntity.profile(Samples.seller.publicKey).bech32) == nil)
        #expect(ListingShareLink(naddr: "naddr1notalink") == nil)
        #expect(ListingShareLink(.sample("bike-1"), relays: [Self.relay]) == nil)
        #expect(ListingShareLink(.sample(article.tagValue), relays: [Self.relay]) == nil)

        let otherKind = ListingEventFormat(kind: Event.Kind(rawValue: 30_403))
        let link = try #require(ListingShareLink(Samples.listingID, relays: [Self.relay]))
        #expect(ListingShareLink(naddr: link.naddr, format: otherKind) == nil)
        #expect(ListingShareLink(Samples.listingID, relays: [Self.relay], format: otherKind) == nil)
    }
}
