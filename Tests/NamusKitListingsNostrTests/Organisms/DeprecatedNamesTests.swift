import Foundation
import NamusKitCore
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitModeration
import NamusKitNostr
import NamusKitTesting
import Testing

/// The names 0.1.0 had for the moderators' labels, kept for one minor as deprecated forwarders onto the operator's
/// feed: a configuration's moderators, whose keys nothing reads, a format's moderation namespace, and the codec's label
/// writer and reader, which write and read the coarse words alone, never a reason.
///
/// The configuration's test reads through the service, so the suite sits with the organisms.
@Suite(.timeLimit(.minutes(1)))
struct DeprecatedNamesTests {
    @available(*, deprecated, message: "Tests the moderators' keys a configuration took")
    @Test("A configuration keeps the moderators' keys it's given, and the service reads no label by them")
    func moderatorsAreUnread() async throws {
        let market = try Marketplace()
        var configuration = NostrListingService.Configuration(
            relay: Marketplace.appURL, indexing: Marketplace.indexing, moderators: [Samples.moderator.publicKey]
        )
        let service = NostrListingService(
            relays: market.relays, signer: LocalSigner(Samples.seller), people: .npub, codec: market.codec,
            configuration: configuration, store: market.store, photos: nil, moderation: nil,
            now: { Samples.now }, log: .disabled
        )
        let label = try OperatorFixture.label("removed", on: Samples.listingID, in: "moderation")
        try await market.keep(label, on: market.app)

        let listing = try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write)

        #expect(configuration.moderators == [Samples.moderator.publicKey])
        #expect(try await service.listing(listing.id).moderation == nil)
        configuration.moderators = []
        #expect(configuration == NostrListingService.Configuration(
            relay: Marketplace.appURL, indexing: Marketplace.indexing
        ))
    }

    @available(*, deprecated, message: "Tests the moderation namespace a format named")
    @Test("A format keeps the moderation namespace it's named with, \"moderation\" by default")
    func formatsModerationNamespace() {
        #expect(ListingEventFormat().moderationNamespace == "moderation")
        #expect(ListingEventFormat(moderationNamespace: "example.moderation").moderationNamespace
            == "example.moderation")
        #expect(ListingEventFormat(moderationNamespace: "moderation") == ListingEventFormat())
    }

    @available(*, deprecated, message: "Tests the codec's label writer")
    @Test("The codec's label of a removal or a restriction is the coarse word alone, and of any other outcome none")
    func labelWritesTheCoarseWord() throws {
        let codec = ListingEventCodec(categories: try Samples.categories())
        let removal = ModerationDecision(
            outcome: .removed,
            reasons: [.init(id: "prohibited-item", title: "Prohibited item", details: "Weapons aren't allowed.")],
            decisionDate: Samples.now
        )
        let restriction = ModerationDecision(outcome: .restricted, decisionDate: Samples.now)

        let removed = try codec.label(removal, for: Samples.listingID, by: Samples.moderator.publicKey)
        let restricted = try codec.label(restriction, for: Samples.listingID, by: Samples.moderator.publicKey)

        #expect(removed.kind == .label)
        #expect(removed.author == Samples.moderator.publicKey)
        #expect(removed.createdAt == Samples.now)
        #expect(removed.content.isEmpty)
        #expect(removed.tags.map(\.fields) == [
            ["L", "moderation"],
            ["l", "removed", "moderation"],
            ["a", Samples.listingID.rawValue]
        ])
        #expect(restricted.tags.map(\.fields).contains(["l", "warning", "moderation"]))
        for outcome in [ModerationDecision.Outcome.approved, .rejected, .amended, .reinstated, .dismissed] {
            #expect(throws: ListingsError.unsupported) {
                try codec.label(
                    ModerationDecision(outcome: outcome, decisionDate: Samples.now),
                    for: Samples.listingID,
                    by: Samples.moderator.publicKey
                )
            }
        }
        #expect(throws: ListingsError.notFound) {
            try codec.label(removal, for: .sample(Samples.postKey), by: Samples.moderator.publicKey)
        }
    }

    @available(*, deprecated, message: "Tests the codec's label reader")
    @Test("The codec reads a label's coarse word as the listing's decision, never a reason, and nothing else")
    func decisionReadsTheCoarseWord() throws {
        let codec = ListingEventCodec(categories: try Samples.categories())
        let removed = try OperatorFixture.label("removed", on: Samples.listingID, in: "moderation")
        let held = try OperatorFixture.label("held", on: Samples.listingID, in: "moderation", by: Samples.buyer)

        let read = try #require(codec.decision(from: removed))

        #expect(read.listingID == Samples.listingID)
        #expect(read.decision == ModerationDecision(outcome: .removed, decisionDate: removed.createdAt))
        #expect(codec.decision(from: held)?.decision.outcome == .restricted)
        let listing = Samples.listingID.rawValue
        let ignored: [[Event.Tag]] = [
            [Event.Tag("L", ["other"]), Event.Tag("l", ["removed", "other"]), Event.Tag("a", [listing])],
            [Event.Tag("L", ["moderation"]), Event.Tag("l", ["rejected", "moderation"]), Event.Tag("a", [listing])],
            [Event.Tag("L", ["moderation"]), Event.Tag("l", ["removed", "moderation"])]
        ]
        for tags in ignored {
            let label = try UnsignedEvent(author: Samples.moderator.publicKey, kind: .label, tags: tags,
                                          createdAt: Samples.now).signed(with: Samples.moderator)
            #expect(codec.decision(from: label) == nil)
        }
    }
}
