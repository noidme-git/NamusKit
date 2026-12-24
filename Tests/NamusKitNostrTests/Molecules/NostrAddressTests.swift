import NamusKitNostr
import Testing

/// What NIP-05 allows in an address: a name of `a-z0-9-_.`, lowercased, at a domain, and `_@domain` shown as the
/// domain alone. The domains are made up.
struct NostrAddressTests {
    @Test func aNameAndADomainAreReadLowercased() throws {
        let address = try #require(NostrAddress("Harbour.Master_2-b@Example.COM"))
        #expect(address.name == "harbour.master_2-b")
        #expect(address.domain == "example.com")
        #expect(address.description == "harbour.master_2-b@example.com")
    }

    @Test func theDomainsOwnNameShowsAsTheDomain() throws {
        let root = try #require(NostrAddress("_@example.com"))
        #expect(root.name == "_")
        #expect(root.description == "example.com")
        #expect(NostrAddress("example.com") == root)
        #expect(NostrAddress("  harbour@example.com\n") == NostrAddress("harbour@example.com"))
    }

    @Test(arguments: ["harbour@example.com", "_@example.com", "a.b-c_d@sub.example.org"])
    func anAddressReadsBackFromWhatItShows(_ text: String) throws {
        let address = try #require(NostrAddress(text))
        #expect(NostrAddress(address.description) == address)
    }

    @Test(arguments: [
        "", "@example.com", "harbour@", "har bour@example.com", "harbour+tag@example.com", "hår@example.com",
        "harbour@@example.com", "harbour@exa mple.com", "harbour@example", "harbour@-a.example.com",
        "harbour@a-.example.com", "harbour@example..com", "harbour@example.com:8080", "harbour@example.com/path",
        "harbour@münchen.example"
    ])
    func whatIsntAnAddressIsRefused(_ text: String) {
        #expect(NostrAddress(text) == nil)
    }
}
