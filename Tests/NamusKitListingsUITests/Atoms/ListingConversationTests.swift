import Foundation
import NamusKitChatUI
import NamusKitListings
import NamusKitListingsUI
import NamusKitUI
import SwiftUI
import Testing

/// A conversation about a listing: the subject that names the listing, in the form the app chose, and back; and the
/// listing pinned over the conversation, with where it stands as its highlight in the app's words.
@MainActor
struct ListingConversationTests {
    /// A listing named by its event address, as a backend on Nostr relays names one.
    static let address = Listing.ID.sample("30402:" + String(repeating: "ab", count: 32) + ":road-bicycle")

    // MARK: The subject

    @Test("By default the subject is the listing's identifier as it is, and gives the listing back")
    func identifierForm() throws {
        let subject = try #require(ConversationRecord.Subject(Listing.ID.sample("bike-1")))
        #expect(subject.rawValue == "bike-1")
        #expect(Listing.ID(subject) == .sample("bike-1"))
    }

    @Test("A listing named by its event address is the subject as it is")
    func eventAddress() throws {
        let subject = try #require(ConversationRecord.Subject(Self.address, form: .identifier))
        #expect(subject.rawValue == Self.address.rawValue)
        #expect(Listing.ID(subject, form: .identifier) == Self.address)
    }

    @Test("A prefixed form marks the listings' subjects, and names no listing by another subject")
    func prefixedForm() throws {
        let form = ListingSubjectForm.prefixed("listing:")
        let subject = try #require(ConversationRecord.Subject(Listing.ID.sample("bike-1"), form: form))
        #expect(subject.rawValue == "listing:bike-1")
        #expect(Listing.ID(subject, form: form) == .sample("bike-1"))
        #expect(Listing.ID(.sample("order:17"), form: form) == nil)
        #expect(Listing.ID(.sample("listing:"), form: form) == nil)
    }

    @Test("A form whose text doesn't fit a subject's 128 bytes gives no subject")
    func tooLong() {
        let longest = Listing.ID.sample(String(repeating: "x", count: 128))
        #expect(ConversationRecord.Subject(longest) != nil)
        #expect(ConversationRecord.Subject(longest, form: .prefixed("listing:")) == nil)
    }

    @Test("An app's own form names its listings its own way, both ways")
    func ownForm() throws {
        let form = ListingSubjectForm(
            subject: { id in id.rawValue.uppercased() },
            listingID: { text in Listing.ID(rawValue: text.lowercased()) }
        )
        let subject = try #require(ConversationRecord.Subject(Listing.ID.sample("bike-1"), form: form))
        #expect(subject.rawValue == "BIKE-1")
        #expect(Listing.ID(subject, form: form) == .sample("bike-1"))
    }

    // MARK: The item on top

    /// The words of each highlight of `summary`, in English.
    static func highlights(_ summary: ProductSummary) -> [String] {
        summary.highlights.map(\.title.words)
    }

    @Test("A live listing pinned over its conversation is shown as its card shows it, with no state")
    func live() {
        let listing = Samples.bicycle()
        let pinned = ProductSummary(conversationAbout: listing, at: Samples.now)
        #expect(pinned == ProductSummary(listing, at: Samples.now))
        #expect(pinned.highlights.isEmpty)
    }

    @Test("A listing sold reads Sold, and one closed without a deal reads Closed")
    func sold() {
        var sold = Samples.bicycle(state: .closed)
        sold.closing = Listing.Closing(outcome: .completed, counterparty: Samples.buyer, closedDate: Samples.day(-1))
        #expect(Self.highlights(ProductSummary(conversationAbout: sold, at: Samples.now)) == ["Sold"])
        var withdrawn = sold
        withdrawn.closing = Listing.Closing(outcome: .withdrawn, closedDate: Samples.day(-1))
        #expect(Self.highlights(ProductSummary(conversationAbout: withdrawn, at: Samples.now)) == ["Closed"])
    }

    @Test("A paused listing reads in the app's words, such as Reserved")
    func pausedInTheAppsWords() {
        let paused = Samples.bicycle(state: .paused)
        #expect(Self.highlights(ProductSummary(conversationAbout: paused, at: Samples.now)) == ["Paused"])
        var words = ListingWords.standard
        words.state = { state, outcome in
            state == .paused ? "Reserved" : ListingWords.standard.state(state, outcome)
        }
        let reserved = ProductSummary(conversationAbout: paused, at: Samples.now, words: words)
        #expect(Self.highlights(reserved) == ["Reserved"])
    }

    @Test("A listing past its expiry by the date shown reads Expired, before the backend says so")
    func expiredByDate() {
        var listing = Samples.bicycle()
        listing.expirationDate = Samples.day(-1)
        #expect(Self.highlights(ProductSummary(conversationAbout: listing, at: Samples.now)) == ["Expired"])
        #expect(ProductSummary(conversationAbout: listing, at: Samples.day(-2)).highlights.isEmpty)
    }

    @Test("The state comes first, before the app's own highlights, and the app's subtitle and notes stay")
    func stateFirst() {
        let paused = Samples.bicycle(state: .paused)
        let pinned = ProductSummary(
            conversationAbout: paused, at: Samples.now,
            subtitle: Text(verbatim: "Riverside"),
            notes: [Highlight(Text(verbatim: "Negotiable"))],
            highlights: [Highlight(Text(verbatim: "Top seller"))]
        )
        #expect(Self.highlights(pinned) == ["Paused", "Top seller"])
        #expect(pinned.notes == [Highlight(Text(verbatim: "Negotiable"))])
        #expect(pinned.subtitle == Text(verbatim: "Riverside"))
    }
}
