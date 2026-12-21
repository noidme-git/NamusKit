import NamusKitCore
import SwiftUI

/// Where an album's tiles go, what it says, and what its taps do: pure value code, and the seam its view goes through.
enum MediaMosaicLook {
    /// The most tiles an album shows; past them, the last counts the rest.
    static let shownMost = 4

    /// The positions of the items shown, row by row: two side by side; three, one over two; four and more, two by
    /// two. One item takes a row of its own, and none takes none.
    static func rows(count: Int) -> [[Int]] {
        switch count {
        case ..<1: []
        case 1: [[0]]
        case 2: [[0, 1]]
        case 3: [[0], [1, 2]]
        default: [[0, 1], [2, 3]]
        }
    }

    /// One tile of an album: an item, and its position among the album's items, which a tap opens. It's known by its
    /// item, and, for an item the album holds more than once, by which time it comes: so a tile and what it holds,
    /// such as a loaded picture, follow the item if the album changes, and two tiles never share one.
    struct Tile<Item: Identifiable>: Identifiable {
        /// The item's position among the album's items.
        let index: Int
        /// The item.
        let item: Item
        /// What the tile is known by.
        let id: TileKey<Item.ID>
    }

    /// What an album's tile is known by: its item's identifier, then which time the item comes among the album's,
    /// from 0.
    struct TileKey<ItemID: Hashable>: Hashable {
        /// The identifier of the tile's item.
        let itemID: ItemID
        /// Which time the item comes among the album's, from 0.
        let occurrence: Int
    }

    /// The tiles of `items`, row by row, where ``rows(count:)`` places them, each known as ``Tile`` says.
    static func tiles<Item: Identifiable>(_ items: [Item]) -> [[Tile<Item>]] {
        var seen: [Item.ID: Int] = [:]
        let shown = items.prefix(shownMost).enumerated().map { index, item in
            let occurrence = seen[item.id, default: 0]
            seen[item.id] = occurrence + 1
            return Tile(index: index, item: item, id: TileKey(itemID: item.id, occurrence: occurrence))
        }
        return rows(count: items.count).map { row in
            row.map { shown[$0] }
        }
    }

    /// How many items there's no room for, which the last tile counts: past the fourth, the rest; otherwise none.
    static func hidden(count: Int) -> Int {
        max(count - shownMost, 0)
    }

    /// What the album is called: "4 photos", "2 videos", or "5 photos and videos" where there are both.
    static func albumWords(_ items: [GalleryItem]) -> LocalizedStringResource {
        let count = items.count
        let videos = items.filter(\.isVideo).count
        if videos == 0 {
            return LocalizedStringResource(
                "\(count) photos",
                bundle: #bundle,
                comment: """
                    VoiceOver's name for photos sent together as an album in a conversation, read before each photo: \
                    4 photos. Always two or more.
                    """
            )
        }
        if videos == count {
            return LocalizedStringResource(
                "\(count) videos",
                bundle: #bundle,
                comment: """
                    VoiceOver's name for videos sent together as an album in a conversation, read before each video: \
                    2 videos. Always two or more.
                    """
            )
        }
        return LocalizedStringResource(
            "\(count) photos and videos",
            bundle: #bundle,
            comment: """
                VoiceOver's name for photos and videos sent together as an album in a conversation, read before each \
                of them: 5 photos and videos. Always two or more.
                """
        )
    }

    /// What VoiceOver hears of the album: a group named by ``albumWords(_:)``, whose tiles keep their own words.
    static func accessibility(_ items: [GalleryItem]) -> ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.kit(albumWords(items))))
    }

    /// The count over the last tile: a title's size, which grows with the text as the album's tiles do, in even
    /// digits, in the colour of the surface under it.
    static let moreText = TextLook(.title, usesMonospacedDigits: true, coloring: .inherited)

    /// What VoiceOver hears of the count over the last tile: "2 more", after the tile's own button.
    static func moreAccessibility(hidden: Int) -> ViewAccessibility {
        ViewAccessibility(element: .ignoringParts, label: .words(.kit(KitWords.more(hidden))))
    }

    /// What a tap on a tile does: writes its position, then runs the app's `onOpen` with it.
    static func open(_ index: Int, events: MediaMosaicEvents, onOpen: (Int) -> Void) {
        events.opened(index: index)
        onOpen(index)
    }
}

extension GalleryItem {
    /// Whether the item is a video.
    fileprivate var isVideo: Bool {
        if case .video = kind { true } else { false }
    }
}

/// What an album writes to the log, under "ui.media-mosaic": each tap, with the tile's position. Never an item's
/// identifier or what it shows; each tile writes its own.
struct MediaMosaicEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.media-mosaic"

    /// Events written to `log`, under the album's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person opened the item at `index`.
    func opened(index: Int) {
        log.info("opened index=\(index)")
    }
}

/// The space between an album's tiles where it's drawn: the media mosaic tokens over the theme's, at the density there.
struct MediaMosaicSpacing: Hashable {
    /// The space between tiles, across and down.
    let spacing: CGFloat

    /// The spacing of an album with `tokens` in `theme`.
    init(_ tokens: MediaMosaicTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.xxSmall)
    }
}
