import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitListingsUI
import NamusKitUI
import Testing

/// A photo removed from the draft's grid goes from the form at once, but the centre keeps it, its upload and its bytes,
/// until the removal's Undo has gone: Undo puts it back where it was, and only then is its uploaded copy deleted. It
/// drives the centre over the in-memory service, so it sits with the organisms.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct DraftPhotoRemovalTests {
    /// A fixture whose draft has three photos, each uploaded.
    static func threePhotos() async throws -> DraftFixture {
        let fixture = try await DraftFixture.make()
        for byte: UInt8 in [1, 2, 3] {
            try await fixture.model.addPhoto(Data([byte]), contentType: "image/jpeg")
        }
        #expect(await eventually {
            fixture.model.photos.wrappedValue.count == 3
                && fixture.model.photos.wrappedValue.allSatisfy { $0.upload == .complete }
        })
        return fixture
    }

    /// How many uploaded copies the backend was asked to delete.
    static func deletes(_ fixture: DraftFixture) async -> Int {
        await fixture.service.requests.count { $0.kind == .deletePhoto }
    }

    /// A new model of the fixture's draft, as the centre keeps it, as when the person opens the form again.
    static func reopen(_ fixture: DraftFixture) async throws -> ListingDraftModel {
        let draft = try #require(await fixture.kept)
        let categories = try #require(await fixture.center.snapshot.categories)
        return ListingDraftModel(
            center: fixture.center, draft: draft, categories: categories, currencyCode: "EUR", clock: fixture.clock
        )
    }

    /// The identifiers of the photos the grid shows.
    static func shownIDs(_ model: ListingDraftModel) -> [String] {
        model.photos.wrappedValue.map(\.id)
    }

    @Test("A removed photo stays with the centre while its Undo shows, and Undo puts it back where it was")
    func undo() async throws {
        let fixture = try await Self.threePhotos()
        let model = fixture.model
        let shown = model.photos.wrappedValue
        model.photos.wrappedValue = [shown[0], shown[2]]
        #expect(Self.shownIDs(model) == [shown[0].id, shown[2].id])
        #expect(model.photoRemoval.wrappedValue?.count == 1)

        await model.flush()
        #expect(await fixture.kept?.content.photos.map(\.id.rawValue) == shown.map(\.id))
        let removed = try #require(await fixture.kept?.content.photos[1])
        #expect(await fixture.center.photoData(removed.id) == Data([2]))

        model.undoPhotoRemoval()
        #expect(Self.shownIDs(model) == shown.map(\.id))
        #expect(model.photos.wrappedValue.allSatisfy { $0.upload == .complete })
        #expect(model.photoRemoval.wrappedValue == nil)
        await model.flush()
        #expect(await Self.deletes(fixture) == 0)
    }

    @Test("Undo in a toast's order, the toast gone first, puts the photo back where it was, and the centre keeps it")
    func undoAfterToastGoes() async throws {
        let fixture = try await Self.threePhotos()
        let model = fixture.model
        let shown = model.photos.wrappedValue
        model.photos.wrappedValue = [shown[0], shown[2]]
        await model.flush()

        // A toast's Undo takes the toast away first, which writes nil to its item, and then runs.
        model.photoRemoval.wrappedValue = nil
        #expect(model.photoRemoval.wrappedValue == nil)
        model.undoPhotoRemoval()
        await model.flush()

        #expect(Self.shownIDs(model) == shown.map(\.id))
        #expect(await fixture.kept?.content.photos.map(\.id.rawValue) == shown.map(\.id))
        let putBack = try #require(await fixture.kept?.content.photos[1])
        #expect(await fixture.center.photoData(putBack.id) == Data([2]))
        #expect(await Self.deletes(fixture) == 0)
    }

    @Test("An Undo just after its toast goes puts back its own removal, not one whose toast went before it")
    func undoAfterEarlierToastWent() async throws {
        let fixture = try await Self.threePhotos()
        let model = fixture.model
        let shown = model.photos.wrappedValue
        model.photos.wrappedValue = [shown[0], shown[2]]
        model.photoRemoval.wrappedValue = nil
        model.photos.wrappedValue = [shown[0]]
        #expect(model.photoRemoval.wrappedValue?.count == 1)

        model.photoRemoval.wrappedValue = nil
        model.undoPhotoRemoval()
        await model.flush()

        #expect(Self.shownIDs(model) == [shown[0].id, shown[2].id])
        #expect(await fixture.kept?.content.photos.map(\.id.rawValue) == [shown[0].id, shown[2].id])
        #expect(await eventually { await Self.deletes(fixture) == 1 })
    }

    @Test("Photos removed one after another are each put back in their place, and each removal shows anew")
    func undoSeveral() async throws {
        let fixture = try await Self.threePhotos()
        let model = fixture.model
        let shown = model.photos.wrappedValue
        model.photos.wrappedValue = [shown[0], shown[1]]
        let first = try #require(model.photoRemoval.wrappedValue)
        model.photos.wrappedValue = [shown[1]]
        let second = try #require(model.photoRemoval.wrappedValue)
        #expect(second.id != first.id)
        #expect(second.count == 2)

        model.undoPhotoRemoval()
        #expect(Self.shownIDs(model) == shown.map(\.id))
    }

    @Test("Once a toast that timed out has its turn, the centre drops the photo and its copy; Undo does nothing")
    func undoGone() async throws {
        let fixture = try await Self.threePhotos()
        let model = fixture.model
        let shown = model.photos.wrappedValue
        model.photos.wrappedValue = [shown[0], shown[2]]
        // The toast times out: it goes with no Undo after it.
        model.photoRemoval.wrappedValue = nil
        #expect(model.photoRemoval.wrappedValue == nil)

        await model.flush()
        #expect(await fixture.kept?.content.photos.map(\.id.rawValue) == [shown[0].id, shown[2].id])
        #expect(await eventually { await Self.deletes(fixture) == 1 })
        model.undoPhotoRemoval()
        #expect(Self.shownIDs(model) == [shown[0].id, shown[2].id])
    }

    @Test("Leaving the form while a removal's Undo shows lets the photo go: the draft opened again doesn't have it")
    func leaveWithRemoval() async throws {
        let fixture = try await Self.threePhotos()
        let model = fixture.model
        let shown = model.photos.wrappedValue
        model.photos.wrappedValue = [shown[0], shown[2]]
        #expect(model.photoRemoval.wrappedValue != nil)

        await model.leave()
        let reopened = try await Self.reopen(fixture)
        #expect(Self.shownIDs(reopened) == [shown[0].id, shown[2].id])
        #expect(await eventually { await Self.deletes(fixture) == 1 })
    }

    @Test("A photo put back through the binding while its Undo shows is kept as it was")
    func putBackThroughBinding() async throws {
        let fixture = try await Self.threePhotos()
        let model = fixture.model
        let shown = model.photos.wrappedValue
        model.photos.wrappedValue = [shown[0], shown[2]]
        model.photos.wrappedValue = shown
        #expect(Self.shownIDs(model) == shown.map(\.id))
        #expect(model.photoRemoval.wrappedValue == nil)

        model.photoRemoval.wrappedValue = nil
        await model.flush()
        #expect(await fixture.kept?.content.photos.map(\.id.rawValue) == shown.map(\.id))
        #expect(await Self.deletes(fixture) == 0)
    }

    @Test("Submitting sends the draft without the photos removed, whose Undo then goes")
    func submitWithRemoval() async throws {
        let fixture = try await DraftFixture.make()
        let model = fixture.model
        try await fixture.fillIn()
        try await model.addPhoto(Data([4]), contentType: "image/jpeg")
        let shown = model.photos.wrappedValue
        model.photos.wrappedValue = [shown[0]]

        let write = try #require(await model.submit())
        #expect(model.photoRemoval.wrappedValue == nil)
        #expect(await fixture.center.outcome(of: write) == .applied)
        let listing = try #require(await fixture.service.listings.first)
        #expect(listing.content.photos.map(\.id.rawValue) == [shown[0].id])
    }
}
