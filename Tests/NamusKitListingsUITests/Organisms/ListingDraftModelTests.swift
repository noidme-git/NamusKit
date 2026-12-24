import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitListingsUI
import NamusKitUI
import SwiftUI
import Testing

/// The model behind a listing's form: its bindings write into the draft, it keeps the draft once after the person
/// stops, it shows errors once a field is left or a submit is tried, it loads options as the values they depend on
/// change, and it submits through the centre, which fits the values. It drives the centre over the in-memory service,
/// so it sits with the organisms.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ListingDraftModelTests {
    // MARK: Bindings

    @Test("Each binding writes its field into the draft, and reads it back")
    func bindings() async throws {
        let model = try await DraftFixture.make().model
        model.text(.title).wrappedValue = "Road bicycle"
        model.text(.details).wrappedValue = "Serviced"
        model.price.wrappedValue = 500
        model.upperPrice.wrappedValue = 800
        model.pricePeriod.wrappedValue = .month
        model.isNegotiable.wrappedValue = true
        model.choice(Samples.kind).wrappedValue = "electric"
        model.amount(Samples.frameSize).wrappedValue = 56
        model.amount(Samples.deposit).wrappedValue = 150
        model.flag(Samples.lights).wrappedValue = true
        model.choices(Samples.colours).wrappedValue = ["black", "red"]
        model.text(.attribute(Samples.serial)).wrappedValue = "WX1234"
        model.date(Samples.available).wrappedValue = Date(timeIntervalSince1970: 1_804_000_000)
        model.locality.wrappedValue = Listing.Locality(name: "Riverside")

        let content = model.draft.content
        #expect(content.title == "Road bicycle")
        #expect(content.details == "Serviced")
        #expect(content.pricing == Listing.Pricing(
            amount: 500, upperAmount: 800, currencyCode: "EUR", period: .month, isNegotiable: true
        ))
        #expect(content.attributes == [
            Samples.kind: .choice(["electric"]),
            Samples.frameSize: .number(56),
            Samples.deposit: .money(150, currencyCode: "EUR"),
            Samples.lights: .flag(true),
            Samples.colours: .choice(["black", "red"]),
            Samples.serial: .text("WX1234"),
            Samples.available: .date(DateComponents(year: 2027, month: 3, day: 2))
        ])
        #expect(content.locality == Listing.Locality(name: "Riverside"))
        #expect(model.choice(Samples.kind).wrappedValue == "electric")
        #expect(model.amount(Samples.deposit).wrappedValue == 150)
        #expect(model.date(Samples.available).wrappedValue == Date(timeIntervalSince1970: 1_803_945_600))
    }

    @Test("Clearing a field removes its value, and a part of the price waits for a price")
    func clearing() async throws {
        let model = try await DraftFixture.make().model
        model.upperPrice.wrappedValue = 800
        #expect(model.draft.content.pricing == nil)
        model.price.wrappedValue = 500
        model.choice(Samples.kind).wrappedValue = "road"
        model.text(.attribute(Samples.serial)).wrappedValue = "WX1234"
        model.price.wrappedValue = nil
        model.choice(Samples.kind).wrappedValue = nil
        model.text(.attribute(Samples.serial)).wrappedValue = ""
        #expect(model.draft.content.pricing == nil)
        #expect(model.draft.content.attributes.isEmpty)
    }

    @Test("The attributes asked are those for the form that apply to the values so far")
    func attributes() async throws {
        let model = try await DraftFixture.make().model
        let asked = [Samples.kind, Samples.frameSize, Samples.year, Samples.deposit, Samples.colours, Samples.model,
                     Samples.serial, Samples.available]
        #expect(model.attributes.map(\.key) == asked)
        model.choice(Samples.kind).wrappedValue = "electric"
        #expect(model.attributes.map(\.key).contains(Samples.lights))
    }

    @Test("What each field needs comes from the schema")
    func requiredAndLimits() async throws {
        let model = try await DraftFixture.make().model
        let required: [ListingField] = [.category, .title, .price, .photos, .locality, .attribute(Samples.kind)]
        let optional: [ListingField] = [.details, .attribute(Samples.year), .attribute(Samples.colours)]
        #expect(required.allSatisfy(model.isRequired))
        #expect(optional.allSatisfy { !model.isRequired($0) })
        #expect(model.limit(for: .title) == 60)
        #expect(model.limit(for: .details) == 500)
        #expect(model.limit(for: .photos) == 8)
        #expect(model.limit(for: .attribute(Samples.serial)) == 20)
        #expect(model.limit(for: .attribute(Samples.colours)) == 2)
        #expect(model.limit(for: .price) == nil)
    }

    // MARK: Keeping

    @Test("The draft is kept once, a delay after the last change, and not before")
    func autosave() async throws {
        let sink = InMemoryLogSink()
        let fixture = try await DraftFixture.make(log: Log(category: "test", sink: sink, minimumLevel: .debug))
        let model = fixture.model
        model.text(.title).wrappedValue = "Road"
        await fixture.clock.waitForStartedSleeps(count: 1)
        model.text(.title).wrappedValue = "Road bicycle"
        await fixture.clock.waitForStartedSleeps(count: 2)
        #expect(await eventually { fixture.clock.sleeperCount == 1 })

        fixture.clock.advance(by: .milliseconds(999))
        #expect(fixture.clock.sleeperCount == 1)
        #expect(await fixture.kept?.content.title == "")

        fixture.clock.advance(by: .milliseconds(1))
        #expect(await eventually { await fixture.kept?.content.title == "Road bicycle" })
        let kept = sink.entries.filter { $0.category == "listings-ui.draft" && $0.message.hasPrefix("Kept the draft") }
        #expect(kept.count == 1)
    }

    @Test("Flushing keeps the draft at once")
    func flush() async throws {
        let fixture = try await DraftFixture.make()
        fixture.model.text(.title).wrappedValue = "Road bicycle"
        await fixture.model.flush()
        #expect(await fixture.kept?.content.title == "Road bicycle")
    }

    // MARK: Problems

    @Test("A field's error shows once it's left, every error once a submit is tried, and nothing is sent")
    func errors() async throws {
        let fixture = try await DraftFixture.make()
        let model = fixture.model
        await model.flush()
        #expect(model.problems.map(\.field).first == .title)
        #expect(model.firstProblemField == .title)
        #expect(model.error(for: .title) == nil)

        model.fieldDidEndEditing(.title)
        #expect(model.error(for: .title)?.reason == .missing)
        #expect(model.error(for: .price) == nil)

        #expect(await model.submit() == nil)
        #expect(model.error(for: .price)?.reason == .missing)
        #expect(model.error(for: .attribute(Samples.kind))?.reason == .missing)
        #expect(model.submitError == nil)
        #expect(await fixture.service.requests.contains { $0.kind == .create } == false)
    }

    @Test("Problems are named by the app's words, and an attribute's by its title, and a step reads its own")
    func problemNames() async throws {
        let model = try await DraftFixture.make().model
        await model.flush()
        let names = Dictionary(uniqueKeysWithValues: model.problems.map { ($0.field, $0.name) })
        #expect(names[.title] == Text(DraftFixture.words.fieldName(.title)))
        #expect(names[.attribute(Samples.kind)] == Text(verbatim: "Kind"))
        #expect(model.problems(in: [.price, .photos]).map(\.field) == [.price, .photos])
    }

    @Test("A change clears its problem, as the centre checks the draft again")
    func recheck() async throws {
        let model = try await DraftFixture.make().model
        await model.flush()
        model.fieldDidEndEditing(.title)
        model.text(.title).wrappedValue = "Road bicycle"
        await model.flush()
        #expect(model.error(for: .title) == nil)
        #expect(model.firstProblemField != .title)
    }

    // MARK: Options

    @Test("A listed choice offers the options whose condition holds")
    func listedOptions() async throws {
        let model = try await DraftFixture.make().model
        #expect(model.options(for: Samples.colours).map(\.id) == ["black", "white", "red"])
        #expect(model.options(for: Samples.frameSize).isEmpty)
    }

    @Test("Loaded options are asked for when the values they depend on change, and only then")
    func loadedOptions() async throws {
        let fixture = try await DraftFixture.make()
        let model = fixture.model
        model.choice(Samples.kind).wrappedValue = "road"
        #expect(await eventually { model.options(for: Samples.model).map(\.id) == ["racer"] })
        model.choice(Samples.kind).wrappedValue = "mountain"
        #expect(await eventually { model.options(for: Samples.model).map(\.id) == ["climber"] })
        let asked = await fixture.optionRequests
        model.text(.title).wrappedValue = "Mountain bicycle"
        model.amount(Samples.frameSize).wrappedValue = 52
        await model.flush()
        #expect(await fixture.optionRequests == asked)
    }

    // MARK: Submitting and photos

    @Test("A draft with no problems is submitted, fitted to its schema: a value that doesn't apply is dropped")
    func submit() async throws {
        let fixture = try await DraftFixture.make()
        let model = fixture.model
        try await fixture.fillIn()
        model.flag(Samples.lights).wrappedValue = true
        let write = try #require(await model.submit())
        #expect(await fixture.center.outcome(of: write) == .applied)
        let listing = try #require(await fixture.service.listings.first)
        #expect(listing.content.title == "Road bicycle, 56 cm frame")
        #expect(listing.content.attributes[Samples.lights] == nil)
        #expect(listing.content.attributes[Samples.kind] == .choice(["road"]))
    }

    @Test("A submit the centre can't take says why")
    func submitError() async throws {
        let fixture = try await DraftFixture.make()
        try await fixture.fillIn()
        _ = try #require(await fixture.model.submit())
        #expect(await fixture.model.submit() == nil)
        #expect(fixture.model.submitError != nil)
    }

    @Test("Photos are added after the others, the cover first, and reordering and removing write through after Undo")
    func photos() async throws {
        let fixture = try await DraftFixture.make()
        let model = fixture.model
        model.text(.title).wrappedValue = "Road bicycle"
        try await model.addPhoto(Data([1]), contentType: "image/jpeg", caption: "Side")
        try await model.addPhoto(Data([2]), contentType: "image/jpeg")
        let shown = model.photos.wrappedValue
        #expect(shown.count == 2)
        #expect(shown.map(\.image.accessibilityLabel) == [Text(verbatim: "Side"), Text(verbatim: "Road bicycle")])
        #expect(shown.map(\.id) == model.draft.content.photos.map(\.id.rawValue))

        model.photos.wrappedValue = shown.reversed()
        #expect(model.draft.content.photos.map(\.id.rawValue) == shown.reversed().map(\.id))
        model.photos.wrappedValue = [shown[0]]
        #expect(model.draft.content.photos.map(\.id.rawValue) == [shown[0].id])
        model.photoRemoval.wrappedValue = nil
        await model.flush()
        #expect(await fixture.kept?.content.photos.map(\.id.rawValue) == [shown[0].id])
    }

    @Test("A photo over the centre's size is refused, and the draft keeps none")
    func photoTooLarge() async throws {
        let fixture = try await DraftFixture.make()
        let tooLarge = Data(count: ListingCenter.Policy.standard.maximumPhotoByteCount + 1)
        await #expect(throws: ListingsError.self) {
            try await fixture.model.addPhoto(tooLarge, contentType: "image/jpeg")
        }
        #expect(fixture.model.draft.content.photos.isEmpty)
    }
}
