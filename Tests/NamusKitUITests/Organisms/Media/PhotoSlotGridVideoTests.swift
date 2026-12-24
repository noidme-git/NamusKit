import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A grid that takes videos as well as photos: a slot that adds each kind, a video's length over its picture and in
/// what VoiceOver reads, the app's help under the grid, and the form's required mark on the slots that add.
@MainActor
struct PhotoSlotGridVideoTests {
    typealias Written = LogCoverageTests.Written
    typealias Look = PhotoSlotGridLook
    typealias Photo = PhotoSlotGrid.Photo

    /// A photo, then a video of a minute and two seconds.
    static let items = [
        Photo(id: "beach", image: ImageReference(id: "beach")),
        Photo(id: "waves", image: ImageReference(id: "waves"), kind: .video(length: .seconds(62)))
    ]

    /// The width the grids here are drawn at.
    static let width: CGFloat = 360

    static func grid(
        _ items: [Photo] = items,
        accepts kinds: [PhotoSlotGrid.Kind] = [.photo, .video],
        help: Text? = nil,
        isRequired: Bool = false
    ) -> some View {
        PhotoSlotGrid(
            .constant(items),
            maximum: 5,
            accepts: kinds,
            help: help,
            isRequired: isRequired,
            onAdd: { _ in },
            onRetry: { _ in }
        )
        .frame(width: width)
    }

    @Test("A slot adds each kind it takes, in the app's order, while there's room for one more; none once it's full")
    func slots() {
        #expect(Look.slots(count: 2, maximum: 6, adding: [.photo, .video])
            == [.photo(0), .photo(1), .add([.photo]), .add([.video]), .empty, .empty])
        #expect(Look.slots(count: 1, maximum: 3, adding: [.photo, .video])
            == [.photo(0), .add([.photo]), .add([.video])], "two places left, a slot for each kind")
        #expect(Look.slots(count: 3, maximum: 3, adding: [.photo, .video]) == [.photo(0), .photo(1), .photo(2)])
        #expect(Look.slots(count: 0, maximum: 3, adding: [.video]) == [.add([.video]), .empty, .empty])
        #expect(Look.slots(count: 0, maximum: 3, adding: [.video, .video, .photo])
            == [.add([.video]), .add([.photo]), .empty], "each kind once")
        #expect(Look.slots(count: 1, maximum: 3) == [.photo(0), .add([.photo]), .empty], "photos alone, unless asked")
    }

    @Test("Each slot that adds runs the app's action with its kind, written at info with the kind")
    func add() {
        let log = ComponentLog()
        let events = PhotoSlotGridEvents(log: log.log)
        var added: [PhotoSlotGrid.Kind] = []
        Look.add(.video, events: events) { added.append($0) }
        Look.add(.photo, events: events) { added.append($0) }
        #expect(added == [.video, .photo])
        #expect(log.written == [Written(.info, "addTapped kind=video"), Written(.info, "addTapped kind=photo")])
    }

    @Test("A grid made as before adds photos alone, from one slot, and reads as it did")
    func photosOnly() {
        let drawn = AppliedAccessibilityReading.values(
            in: PhotoSlotGrid(.constant(Self.items), maximum: 4, onAdd: {}, onRetry: { _ in }).frame(width: Self.width)
        )
        #expect(drawn.contains(Look.addAccessibility([.photo], isRequired: false, placesLeft: 2)))
        #expect(!drawn.contains(Look.addAccessibility([.video], isRequired: false, placesLeft: 2)))
    }

    @Test("Its words: Add Video, beside Add Photo; each slot that adds shows its own symbol")
    func words() {
        #expect(String(localized: Look.addWords(.video)) == "Add Video")
        #expect(String(localized: Look.addWords(.photo)) == "Add Photo")
        #expect(Look.addSymbol(.photo) == "plus", "a photos-only grid looks as it did")
        #expect(Look.addSymbol(.video) != Look.addSymbol(.photo))
    }

    @Test("VoiceOver reads a video as Video, its length in words before its place; each slot that adds by its kind")
    func reading() {
        let video = Look.photoAccessibility(index: 1, count: 2, photo: Self.items[1], isMain: false, actions: [.remove])
        #expect(AccessibilityWords(video).label == "Video")
        #expect(AccessibilityWords(video).value == "1 minute, 2 seconds, 2 of 2")
        let photo = Look.photoAccessibility(index: 0, count: 2, photo: Self.items[0], isMain: true, actions: [])
        #expect(AccessibilityWords(photo).label == "Photo")
        #expect(AccessibilityWords(photo).value == "1 of 2, Main", "a photo reads as it did")
        #expect(AccessibilityWords(Look.addAccessibility([.video], isRequired: false, placesLeft: nil)).label
            == "Add Video")
        let drawn = AppliedAccessibilityReading.values(in: Self.grid())
        #expect(drawn.contains(Look.addAccessibility([.photo], isRequired: false, placesLeft: 3)))
        #expect(drawn.contains(Look.addAccessibility([.video], isRequired: false, placesLeft: 3)))
        let drawnVideo = Look.photoAccessibility(
            index: 1,
            count: 2,
            photo: Self.items[1],
            isMain: false,
            actions: Look.actions(at: 1, in: Self.items, marksMain: true, offersConcealing: false)
        )
        #expect(drawn.contains(drawnVideo))
    }

    @Test("A required grid's slots that add read required, as a required form field's label does")
    func requiredReading() {
        let photo = Look.addAccessibility([.photo], isRequired: true, placesLeft: 3)
        let video = Look.addAccessibility([.video], isRequired: true, placesLeft: 3)
        #expect(AccessibilityWords(photo).label == "Add Photo, required")
        #expect(AccessibilityWords(video).label == "Add Video, required")
        let drawn = AppliedAccessibilityReading.values(in: Self.grid(isRequired: true))
        #expect(drawn.contains(photo))
        #expect(drawn.contains(video))
        #expect(!drawn.contains(Look.addAccessibility([.photo], isRequired: false, placesLeft: 3)))
    }

    /// The pixels of the slot at `index` of a grid drawn by ``ComponentDirection/draw(_:in:direction:)`` in `family`
    /// and `direction`: its columns and rows, from the theme's metrics.
    static func slot(
        _ index: Int,
        in family: Theme.Family,
        direction: LayoutDirection
    ) -> (columns: Range<Int>, rows: Range<Int>) {
        let metrics = PhotoSlotGridMetrics(
            PhotoSlotGridTokens(),
            in: ResolvedTheme(theme: family.theme, settings: .standard)
        )
        let columns = CGFloat(metrics.columns)
        let side = (width - metrics.spacing * (columns - 1)) / columns
        let height = side / metrics.aspectRatio
        let column = CGFloat(index % metrics.columns)
        let row = CGFloat(index / metrics.columns)
        let leading = column * (side + metrics.spacing)
        let left = direction == .leftToRight ? leading : width - leading - side
        let top = row * (height + metrics.spacing)
        // Drawn inside an 8-point margin, at two pixels a point; a pixel an edge only touches counts.
        func pixels(_ start: CGFloat, _ length: CGFloat) -> Range<Int> {
            Int(((8 + start) * 2).rounded(.down))..<Int(((8 + start + length) * 2).rounded(.up))
        }
        return (pixels(left, side), pixels(top, height))
    }

    /// The pixels where `drawn` and `other` differ, as column and row.
    static func changes(between drawn: Pixels, and other: Pixels) -> [(column: Int, row: Int)] {
        (0..<min(drawn.height, other.height)).flatMap { row in
            (0..<min(drawn.width, other.width)).compactMap { column in
                drawn.colour(column: column, row: row) == other.colour(column: column, row: row) ? nil : (column, row)
            }
        }
    }

    @Test(
        "A video shows its length at its picture's bottom leading corner, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func videoLength(family: Theme.Family, direction: LayoutDirection) throws {
        var photos = Self.items
        photos[1].kind = .photo
        let video = try ComponentDirection.draw(Self.grid(), in: family, direction: direction)
        let photo = try ComponentDirection.draw(Self.grid(photos), in: family, direction: direction)
        let changed = Self.changes(between: video, and: photo)
        try #require(!changed.isEmpty, "\(family), \(direction): the length draws")
        // The mark's middle: a theme's shadow spreads its edges past the picture, and its symbol and length can
        // reach past the picture's middle, but its middle stays in the corner.
        let column = Double(changed.map(\.column).reduce(0, +)) / Double(changed.count)
        let row = Double(changed.map(\.row).reduce(0, +)) / Double(changed.count)
        let slot = Self.slot(1, in: family, direction: direction)
        let middle = Double(slot.columns.lowerBound + slot.columns.upperBound) / 2
        let isLeading = direction == .leftToRight ? column < middle : column > middle
        #expect(slot.columns.contains(Int(column)) && isLeading, "\(family), \(direction): leading, at \(column)")
        let halfway = Double(slot.rows.lowerBound + slot.rows.upperBound) / 2
        #expect(slot.rows.contains(Int(row)) && row > halfway, "\(family), \(direction): at the bottom, at \(row)")
    }

    @Test(
        "A required grid marks each slot that adds, and nothing else, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func requiredMark(family: Theme.Family, direction: LayoutDirection) throws {
        let plain = try ComponentDirection.draw(Self.grid(), in: family, direction: direction)
        let required = try ComponentDirection.draw(Self.grid(isRequired: true), in: family, direction: direction)
        let changed = Self.changes(between: required, and: plain)
        #expect(!changed.isEmpty, "\(family), \(direction): the mark draws")
        // The photo, the video, then the slots that add a photo and a video.
        let adds = [Self.slot(2, in: family, direction: direction), Self.slot(3, in: family, direction: direction)]
        #expect(changed.allSatisfy { change in
            adds.contains { $0.columns.contains(change.column) && $0.rows.contains(change.row) }
        }, "\(family), \(direction)")
        for add in adds {
            #expect(changed.contains { add.columns.contains($0.column) && add.rows.contains($0.row) })
        }
    }

    @Test("The app's help shows under the grid, which stays as it was above it", arguments: Theme.Family.allCases)
    func helpUnderTheGrid(family: Theme.Family) throws {
        let plain = try ComponentDirection.draw(Self.grid(), in: family, direction: .leftToRight)
        let helped = try ComponentDirection.draw(
            Self.grid(help: Text(verbatim: "Show the damage clearly")),
            in: family,
            direction: .leftToRight
        )
        #expect(helped.width == plain.width)
        #expect(helped.height > plain.height, "\(family): taller by the help")
        // The grid alone ends where its lower margin starts.
        let gridEnd = plain.height - 16
        let changed = Self.changes(between: helped, and: plain)
        #expect(changed.allSatisfy { $0.row >= gridEnd }, "\(family): the grid doesn't move")
        #expect((gridEnd..<helped.height).contains { row in
            (0..<helped.width).contains { helped.colour(column: $0, row: row).alpha > 0 }
        }, "\(family): the help draws under it")
    }

    @Test(
        "With videos, help and the mark, it draws whole in every theme, from the leading edge in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            Self.grid(help: Text(verbatim: "Show the damage clearly"), isRequired: true).padding(20),
            width: 400,
            height: 620,
            family: family,
            direction: direction
        )
    }

    @Test("At every text size it keeps inside a narrow screen, help and all", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            PhotoSlotGrid(
                .constant(Self.items),
                maximum: 4,
                accepts: [.photo, .video],
                help: Text(verbatim: "Show the damage clearly, from more than one side"),
                isRequired: true,
                onAdd: { _ in },
                onRetry: { _ in }
            ),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
