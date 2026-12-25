import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitModeration
import NamusKitNostr

/// The app's moderators' decisions on listings, from their labels (NIP-32, kind 1985) on the app's relay: for each
/// listing, the newest label one of the moderators signed about its address in the format's moderation namespace, as
/// ``ListingEventCodec/decision(from:)`` reads it. Labels are read newest first, a page at a time, until each listing
/// has its decision or there are none left. A read that fails gives the decisions read so far, so the listings show as
/// their owners published them.
///
/// It writes under "listings-nostr.moderation" by counts and codes, never a listing's address or a moderator's key.
struct ModeratorLabels: Sendable {
    /// How many labels a page reads.
    static let pageSize = 100

    let relays: any RelayService
    /// The app's relay, where the moderators publish their labels.
    let relay: URL
    let moderators: Set<PublicKey>
    let codec: ListingEventCodec
    let log: Log

    init(relays: any RelayService, relay: URL, moderators: Set<PublicKey>, codec: ListingEventCodec, log: Log) {
        self.relays = relays
        self.relay = relay
        self.moderators = moderators
        self.codec = codec
        var log = log
        log.category = "listings-nostr.moderation"
        self.log = log
    }

    /// The newest decision of the moderators' on each of `ids` that has one.
    func decisions(for ids: Set<Listing.ID>) async -> [Listing.ID: ModerationDecision] {
        guard !moderators.isEmpty, !ids.isEmpty else { return [:] }
        let filter = Filter(
            authors: moderators,
            kinds: [.label],
            tags: ["a": Set(ids.map(\.rawValue)), "L": [codec.format.moderationNamespace]]
        )
        var decisions: [Listing.ID: ModerationDecision] = [:]
        var cursor: FetchCursor?
        repeat {
            let page: FetchPage
            do throws(NostrError) {
                page = try await relays.fetch([filter], on: [relay], pageSize: Self.pageSize, after: cursor)
            } catch {
                log.warning("Couldn't read the moderators' labels: \(error)")
                break
            }
            for label in page.events where filter.matches(label) {
                guard let (id, decision) = codec.decision(from: label), ids.contains(id), decisions[id] == nil else {
                    continue
                }
                decisions[id] = decision
            }
            cursor = page.next
        } while cursor != nil && decisions.count < ids.count
        log.debug("Read the moderators' decisions on \(decisions.count) of \(ids.count) listing(s)")
        return decisions
    }
}
