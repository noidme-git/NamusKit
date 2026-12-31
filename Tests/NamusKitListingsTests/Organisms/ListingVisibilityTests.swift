import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitModeration
import Testing

/// Which listings a person sees: NamusKitModeration's policy on each listing as its report subject, with its title and
/// details as the text blocked words are matched against, and the warning a decision puts before it.
@Suite(.timeLimit(.minutes(1)))
struct ListingVisibilityTests {
    /// The sample bicycle, numbered `number`, as `owner`'s, with `details`.
    static func bicycle(_ number: Int, by owner: PersonID = Samples.seller, details: String? = nil) -> Listing {
        var listing = Samples.bicycle()
        listing.id = .sample("bike-\(number)")
        listing.owner = owner
        listing.content.details = details ?? listing.content.details
        return listing
    }

    @Test("Listings keep their order, without a blocked owner's and one whose details hold a blocked word")
    func hidesInOrder() async throws {
        let blockedSeller = PersonID.sample("seller-2")
        let visibility = try await VisibilityFixture.visibility(blocking: [.person(blockedSeller), .word("deposit")])
        let listings = [
            Self.bicycle(1),
            Self.bicycle(2, by: blockedSeller),
            Self.bicycle(3, details: "Pay a deposit first."),
            Self.bicycle(4)
        ]

        let shown = await visibility.visible(listings)

        #expect(shown.map(\.id.rawValue) == ["bike-1", "bike-4"])
    }

    @Test("A warning the operator labels comes with its listing, and a listing shown loses one it was read with")
    func warningsFollowTheDecision() async throws {
        let visibility = try await VisibilityFixture.visibility(
            labels: [VisibilityFixture.label("warning", on: "bike-1")]
        )
        var earlier = Self.bicycle(2)
        earlier.warning = ContentWarning(source: .operator)

        let shown = await visibility.visible([Self.bicycle(1), earlier])

        #expect(shown.map(\.warning) == [ContentWarning(source: .operator), nil])
    }
}
