import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitListingsUI
import Testing

/// The draft model writes to the log it's given, under "listings-ui.draft", at the level docs/KITS.md sets: keeping
/// the draft and the options loaded at debug, a photo added, an upload tried again, photos removed until their Undo
/// goes, put back or let go, and a submit sent at info, a submit refused for problems, options that couldn't load and
/// an upload that couldn't be tried again at warning, and a submit that failed at error; with the draft's identifier
/// redacted, and never a value the person gave. The saved hearts' model writes under "listings-ui.saved": a heart a
/// person changed at info, one that couldn't change at warning. A conversation's moves write under
/// "listings-ui.conversation": the moves offered at debug, a move made at info, one that couldn't be made at warning,
/// never the other person. A conversation's offers write under "listings-ui.offers": a step taken at info, one about
/// another subject at debug, one refused at warning, the offer redacted and never an amount. The mappings are pure
/// value code and write nothing.
///
/// It drives the models over a started centre and the in-memory service, so it sits with the organisms.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))

    /// Every level, through the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    /// What the person writes, each piece of which names "zebra" or is a number no log line holds.
    static let title = "Zebra crossing bicycle"
    static let serial = "ZEBRA-0001"
    static let price: Decimal = 1234.56
    static let forbidden = ["zebra", "Zebra", "ZEBRA", "1234.56", "1234,56", "Riverside"]

    @Test("Keeping, loading, adding a photo and submitting log at their levels, with nothing personal")
    func draftModel() async throws {
        let fixture = try await DraftFixture.make(log: log)
        let model = fixture.model
        let category = "listings-ui.draft"
        let draft = redactor.redact(model.draft.id)

        model.text(.title).wrappedValue = Self.title
        model.text(.attribute(Samples.serial)).wrappedValue = Self.serial
        model.price.wrappedValue = Self.price
        model.locality.wrappedValue = Listing.Locality(name: "Riverside")
        await model.flush()
        expectEntry(.debug, category, "Kept the draft \(draft)")

        #expect(await model.submit() == nil)
        expectEntry(.warning, category, "The draft \(draft) wasn't submitted: it has ")

        model.choice(Samples.kind).wrappedValue = "road"
        #expect(await eventually { !model.options(for: Samples.model).isEmpty })
        expectEntry(.debug, category, "Loaded 1 options of an attribute")

        await fixture.service.setError(.serverUnavailable, for: .options)
        model.choice(Samples.kind).wrappedValue = "mountain"
        #expect(await eventually {
            sink.entries.contains { $0.category == category && $0.message.hasPrefix("Couldn't load") }
        })
        expectEntry(.warning, category, "Couldn't load an attribute's options: ")

        try await model.addPhoto(Data([1]), contentType: "image/jpeg")
        expectEntry(.info, category, "Added a photo to the draft \(draft)")
        await #expect(throws: ListingsError.self) {
            try await model.addPhoto(
                Data(count: ListingCenter.Policy.standard.maximumPhotoByteCount + 1), contentType: "image/jpeg"
            )
        }
        expectEntry(.warning, category, "Couldn't add a photo to the draft \(draft): ")

        model.amount(Samples.frameSize).wrappedValue = 56
        let write = await model.submit()
        #expect(write != nil)
        expectEntry(.info, category, "Submitted the draft \(draft)")
        #expect(await model.submit() == nil)
        expectEntry(.error, category, "Couldn't submit the draft \(draft): ")

        expectNothingPersonal(identifiers: [model.draft.id.rawValue])
    }

    @Test("Trying a photo's upload again logs at info, and one the centre can't try at warning, the draft redacted")
    func uploadRetry() async throws {
        let fixture = try await DraftFixture.make(log: log)
        let model = fixture.model
        let category = "listings-ui.draft"
        let draft = redactor.redact(model.draft.id)
        await fixture.service.setError(.notAllowed, for: .upload)
        try await model.addPhoto(Data([1]), contentType: "image/jpeg")
        let photo = try #require(model.photos.wrappedValue.first)
        #expect(await eventually { model.photos.wrappedValue.first?.upload == .failed })

        await fixture.center.discardDraft(model.draft.id)
        model.retryUpload(of: photo.id)
        expectEntry(.info, category, "Trying a photo's upload again for the draft \(draft)")
        #expect(await eventually {
            sink.entries.contains { $0.category == category && $0.message.hasPrefix("Couldn't try") }
        })
        expectEntry(.warning, category, "Couldn't try a photo's upload again: ")
        expectNothingPersonal(identifiers: [model.draft.id.rawValue, photo.id])
    }

    @Test("Photos removed until their Undo goes, put back, and let go log at info, the draft redacted")
    func photoRemoval() async throws {
        let fixture = try await DraftFixture.make(log: log)
        let model = fixture.model
        let category = "listings-ui.draft"
        let draft = redactor.redact(model.draft.id)
        model.text(.title).wrappedValue = Self.title
        try await model.addPhoto(Data([1]), contentType: "image/jpeg")
        let photo = try #require(model.photos.wrappedValue.first)

        model.photos.wrappedValue = []
        expectEntry(.info, category, "Removed 1 photos from the draft \(draft) until their Undo goes")
        model.undoPhotoRemoval()
        expectEntry(.info, category, "Put back 1 photos removed from the draft \(draft)")
        model.photos.wrappedValue = []
        model.photoRemoval.wrappedValue = nil
        await model.flush()
        expectEntry(.info, category, "Let 1 photos removed from the draft \(draft) go")
        expectNothingPersonal(identifiers: [model.draft.id.rawValue, photo.id])
    }

    @Test("A heart a person changed logs at info, and one that couldn't change at warning, the listing redacted")
    func savedModel() async throws {
        let suite = try await SavedBindingTests(policy: ListingCenter.Policy(maximumSavedListings: 0), log: log)
        let category = "listings-ui.saved"
        let listing = redactor.redact(SavedBindingTests.bicycle)

        suite.model.isSaved(SavedBindingTests.bicycle).wrappedValue = true
        #expect(await eventually { suite.model.failure != nil })
        expectEntry(.info, category, "Saved the listing \(listing)")
        expectEntry(.warning, category, "Couldn't change whether the listing \(listing) is saved: ")
        expectNothingPersonal(identifiers: [SavedBindingTests.bicycle.rawValue])
    }

    @Test("A conversation's moves log at their levels, the listing redacted and the other person never written")
    func conversationActions() async throws {
        let suite = try await MarkSoldFromChatTests(account: Samples.seller, log: log)
        let category = "listings-ui.conversation"
        let listing = redactor.redact(Samples.bicycle().id)

        #expect(await eventually { suite.actions.moves == [.close] })
        expectEntry(.debug, category, "Offers 1 moves on the listing \(listing)")
        #expect(await suite.actions.perform(.resume) == nil)
        expectEntry(.warning, category, "Couldn't make the move resume on the listing \(listing): ")
        #expect(await suite.actions.perform(.close) != nil)
        expectEntry(.info, category, "Made the move close on the listing \(listing)")
        expectNothingPersonal(identifiers: [Samples.bicycle().id.rawValue, Samples.buyer.rawValue])
    }

    @Test("A conversation's offer steps log at their levels, the offer redacted and no amount written")
    func offerPolicy() async throws {
        let suite = try await ListingOfferPolicyTests(rules: .standard, log: log)
        let category = "listings-ui.offers"
        let offer = redactor.redact(ListingOfferPolicyTests.offerID)

        _ = try await suite.policy.receive(ListingOfferPolicyTests.make)
        expectEntry(.info, category, "Took a step of the offer \(offer) from the conversation")
        let ahead = ListingOfferPolicyTests.message(
            "m-2", by: Samples.seller, .counter, 420, at: Samples.now.addingTimeInterval(3_600)
        )
        await #expect(throws: ListingsError.notAllowed) { try await suite.policy.receive(ahead) }
        expectEntry(.warning, category, "A step of the offer \(offer) wasn't taken: ")
        let elsewhere = ListingOfferPolicyTests.message(
            "m-3", by: Samples.buyer, .make, 400, subject: .sample("bike-2")
        )
        #expect(try await suite.policy.receive(elsewhere) == nil)
        expectEntry(.debug, category, "A step of the offer \(offer) is about another subject: nothing taken")
        expectNothingPersonal(identifiers: [
            ListingOfferPolicyTests.offerID.rawValue, Samples.buyer.rawValue, "400", "420"
        ])
    }

    /// Expects an entry at `level` under `category` whose message holds `fragment`.
    func expectEntry(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(found, "No \(level) entry under \(category) says \"\(fragment)\"", sourceLocation: sourceLocation)
    }

    /// Expects no message to show what the person wrote, or `identifiers` in the clear.
    func expectNothingPersonal(identifiers: [String], sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries.filter { $0.category.hasPrefix("listings-ui") }
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        for entry in sink.entries {
            for text in Self.forbidden + identifiers {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}
