import Foundation
import NamusKitListings
import NamusKitNostr

/// A link to a listing for people to share and cite: the listing's address as an `naddr` (NIP-19), with the relays
/// where it can be read as hints, which the app puts in a link of its own, such as a universal link.
///
/// The address names whichever version of the listing is newest, so a link shared once still opens the listing after
/// its owner edits it, and stays the one identifier to cite for it. The listing a link opens is named by that address,
/// as the service names it, so the app finds the listing, and a conversation about it, as it does from the listing
/// itself.
///
/// Only `wss` relays are hints: a link is public, and a hint without TLS would have the people who open it read in the
/// clear. A link leaves the others out, and drops them from a link written elsewhere as it reads it.
///
/// ```swift
/// guard let link = ListingShareLink(listing.id, relays: [relayURL]) else { return }  // nil for another backend's
/// let shared = URL(string: "https://market.example/listing/\(link.naddr)")
///
/// if let link = ListingShareLink(naddr: opened.lastPathComponent) {
///     let listing = try await center.listing(link.listingID)
/// }
/// ```
///
/// Pure value code: it doesn't log.
public struct ListingShareLink: Sendable, Hashable {
    /// The listing the link opens, by its address as `a` tags carry it: `<kind>:<owner's key in hex>:<key>`.
    public let listingID: Listing.ID

    /// The relays where the listing may be read, as the link names them: `wss` ones only, in order.
    public let relays: [URL]

    /// The link's text, as people copy and share it: an `naddr`, in lowercase.
    public let naddr: String

    /// The link to the listing `id`, with `relays` as hints; nil when `id` isn't the address of a listing in `format`.
    ///
    /// Hints that aren't `wss` URLs are left out, and so are those NIP-19's limits leave out of a link, as
    /// NamusKitNostr's `NostrEntity` writes it.
    ///
    /// - Parameters:
    ///   - id: The listing, as the service names it.
    ///   - relays: Where the listing may be read, such as the app's relay.
    ///   - format: How the app writes its listings; NIP-99's classified listings by default.
    public init?(_ id: Listing.ID, relays: [URL], format: ListingEventFormat = ListingEventFormat()) {
        guard let address = Event.Address(tagValue: id.rawValue), address.kind == format.kind,
              let text = try? NostrEntity.address(address, relays: relays.filter(Self.isHint)).bech32 else {
            return nil
        }
        self.init(naddr: text, format: format)
    }

    /// Reads a link from its text, an `naddr` in either case but not both; nil when it isn't one, or names no listing
    /// in `format`: an address of another kind, or one longer than a listing's identifier holds, 128 bytes.
    ///
    /// Hints that aren't `wss` URLs are dropped, so ``naddr`` is the link without them.
    ///
    /// - Parameters:
    ///   - text: The link's text, such as the last part of the app's link.
    ///   - format: How the app writes its listings; NIP-99's classified listings by default.
    public init?(naddr text: String, format: ListingEventFormat = ListingEventFormat()) {
        guard case .address(let address, let hints)? = try? NostrEntity(bech32: text), address.kind == format.kind,
              let id = Listing.ID(rawValue: address.tagValue) else {
            return nil
        }
        let relays = hints.filter(Self.isHint)
        // An identifier within a listing's 128 bytes always fits an naddr's 255, so this never gives nil.
        guard let naddr = try? NostrEntity.address(address, relays: relays).bech32 else { return nil }
        listingID = id
        self.relays = relays
        self.naddr = naddr
    }

    /// Whether `url` may be a link's hint: a `wss` URL.
    private static func isHint(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "wss"
    }
}
