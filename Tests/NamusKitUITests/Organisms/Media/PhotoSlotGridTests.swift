import NamusKitCore
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import NamusKitUI

@MainActor
struct PhotoSlotGridTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = PhotoSlotGridLook
    private typealias Photo = PhotoSlotGrid.Photo

    /// Three photos of the person's own: a beach, then hills hidden from others, then a river still uploading.
    static let photos = [
        Photo(id: "beach", image: ImageReference(id: "beach")),
        Photo(id: "hills", image: ImageReference(id: "hills"), isConcealed: true),
        Photo(id: "river", image: ImageReference(id: "river"), upload: .transferring(progress: 0.4))
    ]

    private static func grid(
        _ photos: HeldValue<[Photo]>,
        offersConcealing: Bool = true,
        onRetry: @escaping (Photo.ID) -> Void = { _ in }
    ) -> some View {
        PhotoSlotGrid(photos.binding, maximum: 6, offersConcealing: offersConcealing, onAdd: {}, onRetry: onRetry)
            .frame(width: 360)
    }

    @Test("The photos come first, then the one slot that adds, then, for six or fewer, empty slots up to the most")
    func slots() {
        #expect(Look.slots(count: 2, maximum: 6) == [.photo(0), .photo(1), .add([.photo]), .empty, .empty, .empty])
        #expect(Look.slots(count: 0, maximum: 3) == [.add([.photo]), .empty, .empty])
        #expect(Look.slots(count: 3, maximum: 3) == [.photo(0), .photo(1), .photo(2)], "full: nothing adds")
        #expect(Look.slots(count: 4, maximum: 3).count == 4, "photos past the most still show")
        #expect(Look.slots(count: 0, maximum: 0).isEmpty)
        #expect(Look.emptyPlaces(in: Look.slots(count: 2, maximum: 6)) == [3, 4, 5], "known by their places")
    }

    /// A maximum of 20 drew 17 empty frames past the slot that adds: a page of nothing to scroll past.
    @Test("A grid whose most is past two standard rows ends at the slot that adds; six or fewer keeps its empty slots")
    func largeMaximum() {
        #expect(Look.slots(count: 2, maximum: 20) == [.photo(0), .photo(1), .add([.photo])])
        #expect(Look.slots(count: 2, maximum: 20, adding: [.photo, .video])
            == [.photo(0), .photo(1), .add([.photo]), .add([.video])], "a slot per kind, and no empty one")
        #expect(Look.slots(count: 0, maximum: 7) == [.add([.photo])])
        #expect(Look.slots(count: 4, maximum: 6)
            == [.photo(0), .photo(1), .photo(2), .photo(3), .add([.photo]), .empty])
        #expect(Look.showsEmptySlots(maximum: 6))
        #expect(!Look.showsEmptySlots(maximum: 7))
        #expect(Look.showsEmptySlots(maximum: 1))
        #expect(Look.showsEmptySlots(maximum: 0))
    }

    @Test("Each photo offers what applies where it stands: the first is the main one, the last can't move later")
    func actions() {
        let photos = Self.photos
        #expect(Look.actions(at: 0, in: photos, marksMain: true, offersConcealing: false) == [.moveLater, .remove])
        #expect(Look.actions(at: 1, in: photos, marksMain: true, offersConcealing: true)
            == [.makeMain, .moveEarlier, .moveLater, .reveal, .remove])
        #expect(Look.actions(at: 2, in: photos, marksMain: false, offersConcealing: true)
            == [.moveEarlier, .conceal, .remove])
        var failed = photos
        failed[2].upload = .failed
        #expect(Look.actions(at: 2, in: failed, marksMain: true, offersConcealing: false)
            == [.makeMain, .moveEarlier, .retry, .remove])
    }

    @Test("Each action changes the photos as it says and writes it with the photo's slot, never its identifier")
    func perform() {
        let log = ComponentLog()
        let events = PhotoSlotGridEvents(log: log.log)
        let photos = HeldValue(Self.photos)
        var retried: [Photo.ID] = []
        func run(_ action: Look.Action, _ id: Photo.ID) {
            Look.perform(action, on: id, photos: photos.binding, events: events) { retried.append($0) }
        }
        run(.makeMain, "river")
        #expect(photos.value.map(\.id) == ["river", "beach", "hills"])
        run(.moveLater, "river")
        #expect(photos.value.map(\.id) == ["beach", "river", "hills"])
        run(.moveEarlier, "hills")
        #expect(photos.value.map(\.id) == ["beach", "hills", "river"])
        run(.reveal, "hills")
        #expect(photos.value[1].isConcealed == false)
        run(.conceal, "beach")
        #expect(photos.value[0].isConcealed)
        run(.retry, "river")
        #expect(retried == ["river"])
        run(.remove, "beach")
        #expect(photos.value.map(\.id) == ["hills", "river"])
        #expect(log.written == [
            Written(.info, "mainSet slot=2"),
            Written(.info, "reordered from=0 to=1"),
            Written(.info, "reordered from=2 to=1"),
            Written(.info, "privacyChanged slot=1 isConcealed=false"),
            Written(.info, "privacyChanged slot=0 isConcealed=true"),
            Written(.info, "retryTapped slot=2"),
            Written(.info, "removed slot=0")
        ])
        #expect(!log.written.contains { $0.message.contains("beach") || $0.message.contains("river") })
    }

    @Test("A photo dropped on another takes its place; a drop on itself, or of a photo since gone, changes nothing")
    func drop() {
        let log = ComponentLog()
        let events = PhotoSlotGridEvents(log: log.log)
        let photos = HeldValue(Self.photos)
        func drop(_ id: Photo.ID, onto target: Photo.ID) -> Bool {
            let drags = [PhotoSlotDrag(scope: "grid", photoID: id)]
            return Look.drop(drags, scope: "grid", onto: target, photos: photos.binding, events: events)
        }
        #expect(drop("beach", onto: "river"))
        #expect(photos.value.map(\.id) == ["hills", "river", "beach"])
        #expect(!drop("hills", onto: "hills"), "onto itself")
        #expect(!drop("lake", onto: "hills"), "no longer there")
        #expect(photos.value.map(\.id) == ["hills", "river", "beach"])
        #expect(log.written == [Written(.info, "reordered from=0 to=2")])
    }

    /// A drag carried the photo's place, so where the photos changed while it went on, such as the app putting
    /// another photo first, the drop moved whichever photo had come to that place.
    @Test("A drop moves the photo dragged, found where it is as it drops, though the photos changed since the drag")
    func dropAfterChange() {
        let log = ComponentLog()
        let photos = HeldValue(Self.photos)
        let drag = PhotoSlotDrag(scope: "grid", photoID: "beach")
        // The app put the river first while the beach, dragged from the first place, was on its way.
        photos.value = [Self.photos[2], Self.photos[0], Self.photos[1]]
        let events = PhotoSlotGridEvents(log: log.log)
        #expect(Look.drop([drag], scope: "grid", onto: "hills", photos: photos.binding, events: events))
        #expect(photos.value.map(\.id) == ["river", "hills", "beach"])
        #expect(log.written == [Written(.info, "reordered from=1 to=2")])
    }

    /// A drag carried only a place, so with two grids on screen, or in two windows, a photo dragged from one onto the
    /// other moved the other grid's photo at that place.
    @Test("A photo dragged from another grid is refused, and moves nothing in this one")
    func dropFromAnotherGrid() {
        let log = ComponentLog()
        let photos = HeldValue(Self.photos)
        let moved = Look.drop(
            [PhotoSlotDrag(scope: "other", photoID: "beach")],
            scope: "grid",
            onto: "river",
            photos: photos.binding,
            events: PhotoSlotGridEvents(log: log.log)
        )
        #expect(!moved)
        #expect(photos.value.map(\.id) == Self.photos.map(\.id))
        #expect(log.written.isEmpty)
        #expect(Look.newDragScope() != Look.newDragScope(), "each grid's scope is its own")
    }

    /// A drag was plain text, its grid's scope and the photo's place, so another app took it as words, and text
    /// dropped on the grid was read for a place.
    @Test("A drag travels in a content type of its own, never as text, and only the app's own process sees it")
    func dragType() {
        #expect(!PhotoSlotDrag.contentType.conforms(to: .text))
        #expect(PhotoSlotDrag.contentType != .data, "a type of its own")
        #expect(PhotoSlotDrag.importedContentTypes() == [PhotoSlotDrag.contentType], "it takes nothing else")
        #expect(PhotoSlotDrag.exportedContentTypes(visibility: .all).isEmpty, "no other app sees it")
        #expect(PhotoSlotDrag.exportedContentTypes(visibility: .ownProcess) == [PhotoSlotDrag.contentType])
    }

    @Test("The slot that adds runs the app's action, written at info with what it adds")
    func add() {
        let log = ComponentLog()
        var added = 0
        Look.add(.photo, events: PhotoSlotGridEvents(log: log.log)) { _ in added += 1 }
        #expect(added == 1)
        #expect(log.written == [Written(.info, "addTapped kind=photo")])
    }

    @Test("A photo whose upload fails is written at warning, with its slot, once as it fails")
    func uploadFailed() {
        #expect(Look.failedSlots(from: Self.photos, to: Self.photos).isEmpty)
        var failed = Self.photos
        failed[2].upload = .failed
        #expect(Look.failedSlots(from: Self.photos, to: failed) == [2])
        #expect(Look.failedSlots(from: failed, to: failed).isEmpty, "already failed")
        let log = ComponentLog()
        let photos = HeldValue(Self.photos)
        let stage = Stage(Self.grid(photos).log(log.log))
        photos.value = failed
        stage.show(Self.grid(photos).log(log.log))
        stage.show(Self.grid(photos).log(log.log))
        let written = log.sink.entries.filter { $0.category == PhotoSlotGridEvents.category }.map(Written.init)
        #expect(written == [Written(.warning, "uploadFailed slot=2")])
    }

    @Test("Its words: the actions, the slot that adds, the main photo's badge, and a photo hidden from others")
    func words() {
        #expect(Look.Action.allCases.map { String(localized: Look.words(of: $0)) } == [
            "Make Main Photo", "Move Earlier", "Move Later", "Hide from Others", "Show to Others", "Try Again",
            "Remove"
        ])
        #expect(String(localized: Look.addWords(.photo)) == "Add Photo")
        #expect(String(localized: Look.mainWords) == "Main")
        #expect(String(localized: Look.hiddenWords) == "Hidden from others")
    }

    @Test("VoiceOver reads each photo by its place, main and hidden, offering its actions by name; the slot that adds")
    func accessibility() throws {
        let first = Look.photoAccessibility(index: 0, count: 3, photo: Self.photos[0], isMain: true, actions: [.remove])
        #expect(AccessibilityWords(first).label == "Photo")
        #expect(AccessibilityWords(first).value == "1 of 3, Main")
        let hidden = Look.photoAccessibility(index: 1, count: 3, photo: Self.photos[1], isMain: false, actions: [])
        #expect(AccessibilityWords(hidden).value == "2 of 3, Hidden from others")
        #expect(first.actions.map(\.name) == [.kit(Look.words(of: .remove))])
        let photos = HeldValue(Self.photos)
        let grid = DrawnAccessibility(Self.grid(photos))
        let add = Look.addAccessibility([.photo], isRequired: false, placesLeft: 3)
        #expect(grid.applied.contains(add), "the slot that adds, with the three places left")
        let middle = Look.photoAccessibility(
            index: 1,
            count: 3,
            photo: Self.photos[1],
            isMain: false,
            actions: Look.actions(at: 1, in: Self.photos, marksMain: true, offersConcealing: true)
        )
        #expect(grid.applied.contains(middle))
        try grid.performAction(named: "Make Main Photo")
        #expect(photos.value.first?.id == "hills", "the first photo offering it, the second, became the main one")
    }

    /// The slot that adds said nothing of how many more fit, so past two rows, where the empty frames stop, people
    /// found the most only as the slot went (owner item 39).
    @Test("The slot that adds counts the places left, under its symbol and as its value; with no most it counts none")
    func placesLeft() {
        #expect(Look.placesLeft(count: 2, maximum: 14) == 12)
        #expect(Look.placesLeft(count: 0, maximum: 6) == 6)
        #expect(Look.placesLeft(count: 7, maximum: 6) == 0, "photos past the most leave none")
        #expect(Look.placesLeft(count: 2, maximum: .max) == nil, "a grid that takes any number has no count")
        let twelve = Look.addAccessibility([.photo], isRequired: false, placesLeft: 12)
        #expect(AccessibilityWords(twelve).label == "Add Photo", "its name stays")
        #expect(AccessibilityWords(twelve).value == "12 left")
        #expect(Look.addAccessibility([.photo], isRequired: false, placesLeft: nil).value == nil)
        let photos = Array(Self.photos.prefix(2))
        let drawn = AppliedAccessibilityReading.values(
            in: PhotoSlotGrid(.constant(photos), maximum: 14, onAdd: {}, onRetry: { _ in }).frame(width: 360)
        )
        #expect(drawn.contains(twelve))
        let anyNumber = AppliedAccessibilityReading.values(
            in: PhotoSlotGrid(.constant(photos), maximum: .max, onAdd: {}, onRetry: { _ in }).frame(width: 360)
        )
        #expect(anyNumber.contains(Look.addAccessibility([.photo], isRequired: false, placesLeft: nil)))
        #expect(!anyNumber.map(AccessibilityWords.init).contains { $0.value?.hasSuffix(" left") == true })
    }

    @Test(
        "A slot that adds with its count draws whole in every theme, from the leading edge in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func placesLeftDraws(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            PhotoSlotGrid(.constant(Array(Self.photos.prefix(2))), maximum: 14, onAdd: {}, onRetry: { _ in })
                .frame(width: 360)
                .padding(20),
            width: 400,
            height: 200,
            family: family,
            direction: direction
        )
    }

    @Test("Its columns, shape and spacing come from the photo slot grid tokens; one column at accessibility sizes")
    func tokens() {
        let standard = ResolvedTheme(theme: .solid, settings: .standard)
        let large = ResolvedTheme(theme: .solid, settings: AccessibilityPreferences(dynamicTypeSize: .accessibility2))
        let metrics = PhotoSlotGridMetrics(PhotoSlotGridTokens(), in: standard)
        #expect(metrics.columns == 3)
        // Typed, since two float literals divided compare as Doubles through AnyHashable, never equal to a CGFloat.
        #expect(metrics.aspectRatio == CGFloat(3) / 4)
        #expect(metrics.spacing == standard.spacing.small)
        #expect(PhotoSlotGridMetrics(PhotoSlotGridTokens(), in: large).columns == 1)
        let custom = PhotoSlotGridMetrics(PhotoSlotGridTokens(columns: 2, aspectRatio: 1, spacing: 4), in: standard)
        #expect(custom.columns == 2)
        #expect(custom.aspectRatio == 1)
        #expect(custom.spacing == (4 * standard.density.scale).rounded())
        #expect(PhotoSlotGridMetrics(PhotoSlotGridTokens(columns: 0, aspectRatio: -1), in: standard).columns == 1)
        let overridden = PhotoSlotGridTokens(columns: 2).overridden(by: PhotoSlotGridTokens(spacing: 1))
        #expect(overridden == PhotoSlotGridTokens(columns: 2, spacing: 1))
    }

    @Test(
        "It draws whole in every theme, from the leading edge in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        var failed = Self.photos
        failed[2].upload = .failed
        try ComponentDirection.expectDraws(
            Self.grid(HeldValue(failed)).padding(20),
            width: 400,
            height: 400,
            family: family,
            direction: direction
        )
    }

    @Test("At the largest text size it stays inside a narrow screen", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            PhotoSlotGrid(.constant(Self.photos), maximum: 4, onAdd: {}, onRetry: { _ in }),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
