import NamusKitCore
import SwiftUI

/// Where a grid's items stand among all of them, what its taps and ticks do, when it asks for more, and what VoiceOver
/// hears of a tile: pure value code, and the seam its view goes through.
enum MediaGridLook {
    /// The place of the item `id` among all the items of `sections`, counted from the first section's first; nil for
    /// an item that isn't there.
    static func position(of id: GalleryItem.ID, in sections: [MediaGrid.Section]) -> Int? {
        sections.flatMap(\.items).firstIndex { $0.id == id }
    }

    /// Whether the item `id` showing asks for more: it's the last item of the last section, and the app isn't loading
    /// more already.
    static func needsMore(after id: GalleryItem.ID, in sections: [MediaGrid.Section], isLoadingMore: Bool) -> Bool {
        !isLoadingMore && sections.last?.items.last?.id == id
    }

    /// What a tap on a tile does: writes the item's place, then runs the app's `onOpen` with its identifier.
    static func open(
        _ id: GalleryItem.ID,
        in sections: [MediaGrid.Section],
        events: MediaGridEvents,
        onOpen: (GalleryItem.ID) -> Void
    ) {
        events.opened(index: position(of: id, in: sections))
        onOpen(id)
    }

    /// What a tap on a tile does while the app selects: ticks the item `id` if it isn't, unticks it if it is, and
    /// writes which, with its place.
    static func toggle(
        _ id: GalleryItem.ID,
        in sections: [MediaGrid.Section],
        selection: Binding<Set<GalleryItem.ID>>,
        events: MediaGridEvents
    ) {
        let isOn = !selection.wrappedValue.contains(id)
        if isOn {
            selection.wrappedValue.insert(id)
        } else {
            selection.wrappedValue.remove(id)
        }
        events.toggled(isOn: isOn, index: position(of: id, in: sections))
    }

    /// What the last tile showing does: writes the request, with how many sections there are, then runs the app's
    /// `onNeedsMore`.
    static func askForMore(sections: Int, events: MediaGridEvents, onNeedsMore: () -> Void) {
        events.needsMore(sections: sections)
        onNeedsMore()
    }

    /// What VoiceOver hears of a tile, as a selectable row's: while the app selects, one button joining the
    /// thumbnail's words, selected while it's ticked, which activating ticks or unticks; otherwise a group whose
    /// thumbnail is its own button.
    static func tileAccessibility(isSelecting: Bool, isSelected: Bool) -> ViewAccessibility {
        SelectableRowLook.accessibility(isSelecting: isSelecting, isSelected: isSelected)
    }
}

/// What a grid of photos and videos writes to the log, under "ui.media-grid": each section's place as its heading
/// shows, each request for more, and each item opened or ticked, by its place. Never an item's identifier, a heading
/// or what an item shows; each tile writes its own.
struct MediaGridEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.media-grid"

    /// Events written to `log`, under the grid's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The heading of the section at `index` showed.
    func sectionShown(index: Int) {
        log.debug("section index=\(index)")
    }

    /// The last tile showed, and the grid asked the app for more; it has `sections` sections now.
    func needsMore(sections: Int) {
        log.debug("needsMore sections=\(sections)")
    }

    /// A person opened the item at `index` among all the grid's items; without its place where it isn't among them.
    func opened(index: Int?) {
        if let index {
            log.info("opened index=\(index)")
        } else {
            log.info("opened")
        }
    }

    /// A person ticked, or unticked, the item at `index` among all the grid's items; without its place where it isn't
    /// among them.
    func toggled(isOn: Bool, index: Int?) {
        if let index {
            log.info("toggled isOn=\(isOn) index=\(index)")
        } else {
            log.info("toggled isOn=\(isOn)")
        }
    }
}

/// A grid's tile side and spacing where it's drawn: the media grid tokens over the theme's, at the density there, the
/// side never below the least tap area, as every tile is a tap target, and twice as long at accessibility text sizes.
struct MediaGridMetrics: Hashable {
    /// The least side of a tile: at least ``HitArea/minimumSize``.
    let tileSide: CGFloat
    /// The space between tiles, across and down.
    let spacing: CGFloat

    /// A grid's metrics with `tokens` in `theme`.
    init(_ tokens: MediaGridTokens, in theme: ResolvedTheme) {
        let side = max(
            TokenSafety.densityLength(
                tokens.tileMinimumSide,
                otherwise: (Self.standardSide * theme.density.scale).rounded(),
                in: theme
            ),
            HitArea.minimumSize
        )
        tileSide = theme.stacksContent ? side * 2 : side
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.xxSmall)
    }

    /// A tile's least side at the regular density, when the tokens give none: four columns across most phones.
    static let standardSide: CGFloat = 88
}
