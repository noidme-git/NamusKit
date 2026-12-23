import Foundation
import NamusKitListings
import Testing

/// A listing and its parts: when it's an ad, when a placement lifts it, who makes each move, what a message about it
/// carries, and the currency a price takes by default.
struct ListingTests {
    /// A listing at a moment, and whether it's an ad then.
    struct SponsoredCase: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let listing: Listing
        let isSponsored: Bool

        init(_ description: String, _ listing: Listing, _ isSponsored: Bool) {
            self.testDescription = description
            self.listing = listing
            self.isSponsored = isSponsored
        }
    }

    static let sponsoredCases: [SponsoredCase] = [
        SponsoredCase("live, with a paid placement active", Samples.bicycle(placements: [Samples.placement()]), true),
        SponsoredCase(
            "live, with a paid placement that never ends",
            Samples.bicycle(placements: [Samples.placement(endDate: nil)]),
            true
        ),
        SponsoredCase(
            "live, with a paid placement until tomorrow, and an expiration date to come",
            Samples.bicycle(expirationDate: Samples.day(5), placements: [Samples.placement(endDate: Samples.day(1))]),
            true
        ),
        SponsoredCase("live, with no placement", Samples.bicycle(), false),
        SponsoredCase(
            "live, with a free placement active",
            Samples.bicycle(placements: [Samples.placement(isPaid: false)]),
            false
        ),
        SponsoredCase(
            "live, with a free placement active and a paid one ended",
            Samples.bicycle(placements: [Samples.placement(isPaid: false), Samples.placement(state: .ended)]),
            false
        ),
        SponsoredCase(
            "live, with a paid placement pending",
            Samples.bicycle(placements: [Samples.placement(state: .pending)]),
            false
        ),
        SponsoredCase(
            "live, with a paid placement voided",
            Samples.bicycle(placements: [Samples.placement(state: .voided)]),
            false
        ),
        SponsoredCase(
            "live, with a paid placement that starts tomorrow",
            Samples.bicycle(placements: [Samples.placement(startDate: Samples.day(1))]),
            false
        ),
        SponsoredCase(
            "live, with a paid placement that ends now",
            Samples.bicycle(placements: [Samples.placement(endDate: Samples.now)]),
            false
        ),
        SponsoredCase(
            "live and past its expiration date, with a paid placement active",
            Samples.bicycle(expirationDate: Samples.day(-1), placements: [Samples.placement()]),
            false
        ),
        SponsoredCase(
            "live and expiring now, with a paid placement active",
            Samples.bicycle(expirationDate: Samples.now, placements: [Samples.placement()]),
            false
        ),
        SponsoredCase(
            "paused, with a paid placement active",
            Samples.bicycle(state: .paused, placements: [Samples.placement()]),
            false
        ),
        SponsoredCase(
            "closed, with a paid placement active",
            Samples.bicycle(state: .closed, placements: [Samples.placement()]),
            false
        ),
        SponsoredCase(
            "in review, with a paid placement active",
            Samples.bicycle(state: .inReview, placements: [Samples.placement()]),
            false
        )
    ]

    @Test("A listing is an ad while it's live, unexpired and lifted by a paid placement", arguments: sponsoredCases)
    func sponsored(case sponsored: SponsoredCase) {
        #expect(sponsored.listing.isSponsored(at: Samples.now) == sponsored.isSponsored)
    }

    @Test("A placement lifts its listing while it's active, from its start until its end")
    func placementIsActive() {
        #expect(Samples.placement(startDate: Samples.now).isActive(at: Samples.now))
        #expect(Samples.placement(endDate: Samples.hour(1)).isActive(at: Samples.now))
        #expect(Samples.placement(endDate: nil).isActive(at: Samples.day(400)))
        #expect(Samples.placement(startDate: Samples.hour(1)).isActive(at: Samples.now) == false)
        #expect(Samples.placement(endDate: Samples.now).isActive(at: Samples.now) == false)
        for state in [Listing.Placement.State.pending, .ended, .voided] {
            #expect(Samples.placement(state: state).isActive(at: Samples.now) == false, "\(state)")
        }
    }

    @Test("Each move is made by its owner, the marketplace's moderators or time")
    func movers() {
        let movers: [Listing.Move: Listing.Move.Mover] = [
            .submit: .owner, .edit: .owner, .pause: .owner, .resume: .owner, .close: .owner, .renew: .owner,
            .appeal: .owner, .approve: .moderator, .reject: .moderator, .remove: .moderator, .reinstate: .moderator,
            .expire: .time
        ]
        #expect(Set(movers.keys) == Set(Listing.Move.allCases))
        for (move, mover) in movers {
            #expect(move.mover == mover, "\(move)")
        }
    }

    @Test("A reference to a listing carries its identifier, title, price and first photo")
    func reference() {
        let listing = Samples.bicycle()
        let reference = Listing.Reference(listing)
        #expect(reference.id == .sample("bike-1"))
        #expect(reference.title == "Road bicycle, 56 cm frame")
        #expect(reference.pricing == Listing.Pricing(amount: 450, currencyCode: "EUR", isNegotiable: true))
        #expect(reference.coverURL == URL(string: "https://photos.example/1.jpg"))
    }

    @Test("A reference to a listing without photos has no cover")
    func referenceWithoutPhotos() {
        var listing = Samples.bicycle()
        listing.content.photos = []
        #expect(Listing.Reference(listing).coverURL == nil)
    }

    @Test("A price takes the locale's currency by default")
    func defaultCurrencyIsTheLocales() {
        #expect(Listing.Pricing.defaultCurrencyCode(for: Locale(identifier: "de_DE")) == "EUR")
        #expect(Listing.Pricing.defaultCurrencyCode(for: Locale(identifier: "ja_JP")) == "JPY")
    }

    @Test("A price takes no country's currency when the locale has none")
    func defaultCurrencyWithoutOneIsNone() {
        // Antarctica has no currency of its own.
        #expect(Listing.Pricing.defaultCurrencyCode(for: Locale(identifier: "en_AQ")) == "XXX")
    }
}
