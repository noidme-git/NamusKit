import NamusKitCore
import NamusKitTesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// An avatar's photo, loaded through the app's image loader by the same one load every loaded image goes through.
@MainActor
struct AvatarPhotoTests {
    static let photo = ImageReference(id: "person-42-photo")

    @Test("It asks the loader for the circle's size in pixels, rounded up, and asks nothing without a photo")
    func request() {
        let request = AvatarPhotoLook.request(for: Self.photo, diameter: 40.2, displayScale: 3)
        #expect(request.referenceID == "person-42-photo")
        #expect(request.pixelSize == CGSize(width: 121, height: 121))
        #expect(AvatarPhotoLook.request(for: nil, diameter: 40, displayScale: 2).referenceID == nil)
    }

    @Test("A photo loads through the loader, and its load is written as every loaded image's is, never its reference")
    func loads() async throws {
        let log = ComponentLog()
        let clock = ManualClock()
        let loader = FakeImageLoader(.image, clock: clock, takes: .milliseconds(80))
        let loaded = await AvatarPhotoLook.load(
            Self.photo,
            loader: loader,
            pixelSize: CGSize(width: 80, height: 80),
            stopwatch: Stopwatch(clock),
            events: LoadedImageEvents(log: log.log)
        )
        #expect(loaded?.id == "person-42-photo")
        #expect(loader.pixelSizes == [CGSize(width: 80, height: 80)])
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "loading ref=<redacted>"),
            LogCoverageTests.Written(.debug, "loaded ms=80")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == LoadedImageEvents.category })
        #expect(!log.written.contains { $0.message.contains(Self.photo.id) })
    }

    /// What a load that ends in each outcome writes after its start: a failure's summary at warning; nothing for a
    /// load the view cancelled.
    nonisolated static let outcomes: [(FakeImageLoader.Outcome, [LogCoverageTests.Written])] = [
        (.failure, [LogCoverageTests.Written(.warning, "loadFailed error=FakeLoadFailure.offline")]),
        (.cancelled, [])
    ]

    @Test("The initials stay where the photo fails, written at warning, or its load is cancelled", arguments: outcomes)
    func keepsInitials(outcome: FakeImageLoader.Outcome, outcomeWritten: [LogCoverageTests.Written]) async {
        let log = ComponentLog()
        let loaded = await AvatarPhotoLook.load(
            Self.photo,
            loader: FakeImageLoader(outcome),
            pixelSize: CGSize(width: 80, height: 80),
            stopwatch: Stopwatch(ManualClock()),
            events: LoadedImageEvents(log: log.log)
        )
        #expect(loaded == nil)
        #expect(log.written == [LogCoverageTests.Written(.debug, "loading ref=<redacted>")] + outcomeWritten)
    }

    @Test("Without a loader the initials stay and the fallback is written at notice; without a photo nothing is")
    func withoutLoaderOrPhoto() async {
        let log = ComponentLog()
        let events = LoadedImageEvents(log: log.log)
        let stopwatch = Stopwatch(ManualClock())
        let size = CGSize(width: 80, height: 80)
        let noLoader = await AvatarPhotoLook.load(
            Self.photo,
            loader: nil,
            pixelSize: size,
            stopwatch: stopwatch,
            events: events
        )
        #expect(noLoader == nil)
        #expect(log.written == [LogCoverageTests.Written(.notice, "fallback reason=noLoader")])
        let noPhoto = await AvatarPhotoLook.load(
            nil,
            loader: FakeImageLoader(.image),
            pixelSize: size,
            stopwatch: stopwatch,
            events: events
        )
        #expect(noPhoto == nil)
        #expect(log.written.count == 1, "no photo is no load, and nothing to write")
    }

    @Test("A photo shows only for the reference it was loaded for: a reused row never shows the last person's face")
    func keptForItsReference() {
        let loaded = KeptImage(id: "person-42-photo", image: Image(systemName: "person"))
        #expect(KeptImage.kept(loaded, for: Self.photo)?.id == "person-42-photo")
        #expect(KeptImage.kept(loaded, for: ImageReference(id: "person-7-photo")) == nil)
        #expect(KeptImage.kept(loaded, for: nil) == nil)
    }

    @Test("A reused row drops the last person's photo as the load starts, and keeps none if the new one fails")
    func reusedRow() async {
        let asha = KeptImage(id: "asha", image: Image(systemName: "person"))
        let ravi = ImageReference(id: "ravi")
        #expect(AvatarPhotoLook.photo(for: ravi, showing: asha) == nil, "dropped as the load starts")
        let failed = await Self.loaded(ravi, .failure)
        #expect(AvatarPhotoLook.photo(failed, for: ravi, showing: nil) == nil, "the initials, never the last face")
        let raviPhoto = KeptImage(id: "ravi", image: Image(systemName: "star"))
        #expect(AvatarPhotoLook.photo(raviPhoto, for: ravi, showing: nil) == raviPhoto, "the new person's, once loaded")
        #expect(AvatarPhotoLook.photo(asha, for: ravi, showing: nil) == nil, "never a photo loaded for another")
        #expect(AvatarPhotoLook.photo(for: nil, showing: asha) == nil, "no photo: the initials")
    }

    @Test(
        "A photo shown stays while a sharper one loads for a new size, and where that load fails or is cancelled",
        arguments: [FakeImageLoader.Outcome.failure, .cancelled]
    )
    func resize(outcome: FakeImageLoader.Outcome) async {
        let shown = KeptImage(id: Self.photo.id, image: Image(systemName: "person"))
        #expect(AvatarPhotoLook.photo(for: Self.photo, showing: shown) == shown, "kept as the sharper one loads")
        let sharper = await Self.loaded(Self.photo, outcome)
        #expect(sharper == nil)
        #expect(AvatarPhotoLook.photo(sharper, for: Self.photo, showing: shown) == shown)
        let loaded = KeptImage(id: Self.photo.id, image: Image(systemName: "person.fill"))
        #expect(AvatarPhotoLook.photo(loaded, for: Self.photo, showing: shown) == loaded, "the sharper one, once there")
    }

    /// What a load of `reference` that ends in `outcome` gives an avatar.
    static func loaded(_ reference: ImageReference, _ outcome: FakeImageLoader.Outcome) async -> KeptImage? {
        await AvatarPhotoLook.load(
            reference,
            loader: FakeImageLoader(outcome),
            pixelSize: CGSize(width: 80, height: 80),
            stopwatch: Stopwatch(ManualClock()),
            events: LoadedImageEvents(log: ComponentLog().log)
        )
    }

    @Test("Drawn with its photo, the circle shows the photo over the initials, and nothing past the circle")
    func drawsPhoto() throws {
        let face = try ComponentDirection.probeImage(ComponentDirection.red)
        let drawn = Avatar("Asha", size: .custom(diameter: 40)).showing(face)
        let pixels = try ComponentDirection.draw(drawn, in: .solid, direction: .leftToRight)
        // Drawn at two pixels a point inside 8 points of padding: the circle's centre, then a corner of its frame.
        let centre = 16 + 40
        #expect(pixels.shows(ComponentDirection.red, column: centre, row: centre))
        #expect(!pixels.shows(ComponentDirection.red, column: 17, row: 17), "clipped to the circle")
    }

    @Test("VoiceOver still reads the person's name, as an image, whether or not the photo has loaded")
    func words() {
        let applied = AppliedAccessibilityReading.values(in: Avatar("Asha").photo(Self.photo))
        #expect(applied.contains(AvatarLook.accessibility(name: "Asha")))
        let decorated = AppliedAccessibilityReading.values(in: Avatar("Asha").photo(Self.photo).presence(.online))
        #expect(decorated.contains(DecoratedAvatarLook.accessibility(presence: .online, ring: nil)))
    }
}
