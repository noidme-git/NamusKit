import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct MediaMosaicTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = MediaMosaicLook

    static func photos(_ count: Int) -> [GalleryItem] {
        (0..<count).map { GalleryItem(id: "beach-\($0)", image: ImageReference(id: "beach-\($0)")) }
    }

    static let clip = GalleryItem(id: "clip", image: ImageReference(id: "clip"), kind: .video(length: .seconds(42)))
    static let nothing: (Int) -> Void = { _ in }

    @Test("Two sit side by side; three, one over two; four and more, two by two")
    func rows() {
        #expect(Look.rows(count: 0).isEmpty)
        #expect(Look.rows(count: 1) == [[0]])
        #expect(Look.rows(count: 2) == [[0, 1]])
        #expect(Look.rows(count: 3) == [[0], [1, 2]])
        #expect(Look.rows(count: 4) == [[0, 1], [2, 3]])
        #expect(Look.rows(count: 9) == [[0, 1], [2, 3]])
    }

    @Test("Each tile is an item at its position, known by the item, so a tile follows its item as the album changes")
    func tiles() {
        let tiles = Look.tiles(Self.photos(6))
        #expect(tiles.map { $0.map(\.index) } == [[0, 1], [2, 3]])
        #expect(tiles.map { $0.map(\.item.id) } == [["beach-0", "beach-1"], ["beach-2", "beach-3"]])
        #expect(tiles.map { $0.map(\.id.itemID) } == [["beach-0", "beach-1"], ["beach-2", "beach-3"]])
        #expect(Look.tiles([GalleryItem]()).isEmpty)
    }

    /// Two tiles of one item were known by one identifier, which SwiftUI can't tell apart: one tile could show the
    /// other's picture, or lose it as the album changed.
    @Test("An item the album holds twice is two tiles, each known by which time it comes")
    func repeatedItem() {
        let keys = Look.tiles([Self.clip, Self.photos(1)[0], Self.clip]).joined().map(\.id)
        #expect(keys.map(\.itemID) == ["clip", "beach-0", "clip"])
        #expect(keys.map(\.occurrence) == [0, 0, 1])
        #expect(Set(keys).count == 3)
    }

    /// The tiles sat in rows of their own, each known by the item that led it, so when an item left the album, as one
    /// deleted for everyone does, every tile that moved up became another view and loaded its picture again.
    @Test("An item leaving the album loads only the tile that comes into view; the tiles that move keep their pictures")
    func itemLeaves() async {
        let loader = RecordingImageLoader()
        let photos = Self.photos(5)
        func album(_ items: [GalleryItem]) -> some View {
            MediaMosaic(items, onOpen: Self.nothing)
                .frame(width: 300)
                .imageLoader(loader)
        }
        let stage = Stage(album(photos))
        await settle()
        #expect(Set(loader.identifiers) == ["beach-0", "beach-1", "beach-2", "beach-3"])
        let before = loader.identifiers.count
        stage.show(album(Array(photos.dropFirst())))
        // The settle window: the turns the first loads took to start, and more.
        await settle()
        #expect(Array(loader.identifiers.dropFirst(before)) == ["beach-4"], "\(loader.identifiers)")
    }

    @Test("Past four, the last tile counts the items there's no room for")
    func hidden() {
        #expect(Look.hidden(count: 2) == 0)
        #expect(Look.hidden(count: 4) == 0)
        #expect(Look.hidden(count: 5) == 1)
        #expect(Look.hidden(count: 9) == 5)
    }

    @Test("The album is named by how many there are, and of which kind")
    func albumWords() {
        #expect(String(localized: Look.albumWords(Self.photos(4))) == "4 photos")
        #expect(String(localized: Look.albumWords([Self.clip, Self.clip])) == "2 videos")
        #expect(String(localized: Look.albumWords(Self.photos(4) + [Self.clip])) == "5 photos and videos")
    }

    @Test("A tap opens the item at its position through the app, written at info with the position alone")
    func opens() {
        let log = ComponentLog()
        var opened: [Int] = []
        Look.open(2, events: MediaMosaicEvents(log: log.log)) { opened.append($0) }
        #expect(opened == [2])
        #expect(log.written == [Written(.info, "opened index=2")])
    }

    @Test("VoiceOver hears a group named by the album, then each item as its own button; past four, how many more")
    func drawn() throws {
        let log = ComponentLog()
        var opened: [Int] = []
        let items = Self.photos(6)
        let mosaic = DrawnAccessibility(
            MediaMosaic(items) { opened.append($0) }
                .frame(width: 300)
                .log(log.log)
        )
        #expect(mosaic.applied.contains(Look.accessibility(items)))
        #expect(mosaic.applied.contains(Look.moreAccessibility(hidden: 2)))
        // Drawn with no loader, each tile's photo reads as still loading, and none of them has a label of its own.
        let picture = LoadedImageReading(.loading, of: items[0].image, hasLoader: false)
        let photo = MediaThumbnailLook.accessibility(kind: .photo, picture: picture)
        #expect(mosaic.applied.filter { $0 == photo }.count == 4, "four tiles shown, each its own button")
        try mosaic.activate { $0 == photo }
        #expect(opened.count == 1)
        #expect(log.written.contains { $0.message.hasPrefix("opened index=") })
        #expect(!log.written.contains { $0.message.contains("beach") })
    }

    @Test(
        "It draws in each direction, in every theme, two, three and more than four",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        // Nothing past the albums' own edges, not even the shadow of a count's raised shade. Five rows half as tall
        // as the albums are wide, 500 points, and the gaps between them, whatever a theme's spacing.
        let all = VStack(spacing: 8) {
            MediaMosaic(Self.photos(2), onOpen: Self.nothing)
            MediaMosaic(Self.photos(3), onOpen: Self.nothing)
            MediaMosaic(Self.photos(7), onOpen: Self.nothing)
        }
        try ComponentDirection.expectDraws(all, width: 200, height: 600, family: family, direction: direction)
    }

    @Test("At the largest text size it stays inside a narrow screen", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            MediaMosaic(Self.photos(12), onOpen: Self.nothing),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("The space between its tiles comes from the media mosaic tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(MediaMosaicSpacing(MediaMosaicTokens(), in: theme).spacing == theme.spacing.xxSmall)
        let custom = MediaMosaicSpacing(MediaMosaicTokens(spacing: 6), in: theme)
        #expect(custom.spacing == TokenSafety.length((6 * theme.density.scale).rounded()))
        #expect(MediaMosaicTokens(spacing: 4).overridden(by: MediaMosaicTokens()).spacing == 4)
    }
}
