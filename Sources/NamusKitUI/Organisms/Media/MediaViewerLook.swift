import NamusKitCore
import SwiftUI

/// What a media viewer shows, offers and says, and what its taps and closings do: pure value code, and the seams its
/// views go through.
enum MediaViewerLook {
    /// What VoiceOver's escape asks of the viewer.
    enum Action: Hashable, Sendable {
        /// Close.
        case dismiss
    }

    /// How a person closed the viewer.
    enum DismissReason: Hashable, Sendable, CaseIterable {
        /// Its X button.
        case closeButton
        /// The picture: a swipe down on it, or VoiceOver's escape while it's the element in focus.
        case picture
        /// VoiceOver's escape anywhere else in the viewer.
        case escape
    }

    /// "Photos and videos": VoiceOver's name for the viewer's pages.
    static var titleWords: LocalizedStringResource {
        LocalizedStringResource(
            "Photos and videos",
            bundle: #bundle,
            comment: "VoiceOver's name for the photos and videos a person swipes through one at a time, full screen."
        )
    }

    /// What VoiceOver hears of the viewer: a container, which its escape closes.
    static let accessibility = ViewAccessibility(
        element: .container,
        escape: ViewAccessibility.ActionValue(Action.dismiss)
    )

    /// What VoiceOver hears of who sent an item and when: one element.
    static let detailsAccessibility = ViewAccessibility(element: .combined)

    /// What VoiceOver hears of a view-once item's mark: its words, once.
    static let viewOnceAccessibility = ViewAccessibility(element: .combined)

    /// Whether an action of `kind` is offered on an item with `access`: one that takes the item out of the app, only
    /// on an open item.
    static func offers(_ kind: MediaViewerAction.Kind, on access: MediaViewerItem.Access) -> Bool {
        access == .open || !kind.takesItemOut
    }

    /// The `actions` offered on an item with `access`, in the app's order, each keyed by its kind and its place among
    /// the app's actions of that kind: so a button keeps its identity as items that offer fewer actions come and go.
    static func offered(_ actions: [MediaViewerAction], on access: MediaViewerItem.Access) -> [MediaViewerOffer] {
        var counted: [MediaViewerAction.Kind: Int] = [:]
        return actions.compactMap { action in
            let ordinal = counted[action.kind, default: 0]
            counted[action.kind] = ordinal + 1
            guard offers(action.kind, on: access) else { return nil }
            return MediaViewerOffer(id: MediaViewerOffer.Key(kind: action.kind, ordinal: ordinal), action: action)
        }
    }

    /// What a tap on the small picture on `page` of a gallery's strip does: writes it, by the item's place among the
    /// app's items, then shows that item, counting a move in `moves` for the selection haptic where that changes it,
    /// as a gallery's own strip does.
    static func tapThumbnail(
        _ page: Int,
        of pages: MediaViewerPages,
        selection: Binding<Int>,
        events: MediaViewerEvents,
        moves: inout PositionMoves
    ) {
        let place = pages.place(of: page)
        events.thumbnailTapped(index: place)
        moves.move(selection, to: place)
    }

    /// What a page full screen shows of an item.
    enum Content: Equatable {
        /// The app's player.
        case video
        /// A ``Turntable`` of the app's frames, named by its words.
        case turntable(frames: [ImageReference], label: Text)
        /// The picture to zoom into, a video's frame or a model's picture among them, or the lock of a hidden item.
        case picture
    }

    /// What a page full screen shows of `item`, by the item's one rule
    /// (``GalleryItem/opening(canPlayVideo:canOpenModel:)``): the app's player for a video it plays (`playsVideo`); a
    /// turntable of its frames for a turntable; the picture for anything else, a model among them, and for an item the
    /// person may not see yet, which never plays or turns.
    static func content(of item: GalleryItem, playsVideo: Bool) -> Content {
        if item.opening(canPlayVideo: playsVideo, canOpenModel: false) == .playVideo {
            return .video
        }
        if case .turntable(let frames, let label) = item.kind, item.image != nil {
            return .turntable(frames: frames, label: label)
        }
        return .picture
    }

    /// Whether the item showing, `current`, is zoomed in, among the `zoomed` items whose pages say so: a page out of
    /// view that's still zoomed, such as the one a small picture's tap moved on from, stops nothing.
    static func isZoomed(_ current: MediaViewerItem.ID?, among zoomed: Set<MediaViewerItem.ID>) -> Bool {
        current.map(zoomed.contains) ?? false
    }

    /// Whether a swipe moves between the pages while one `showing` this is in view: not over a photo zoomed in, where a
    /// drag moves the photo, nor over a turntable, where a drag turns it; the small pictures, the indicator and the X
    /// button still move on.
    static func pagesMove(isZoomed: Bool, showing: Content) -> Bool {
        if case .turntable = showing { return false }
        return !isZoomed
    }

    /// Whether the bars show: as a person left them; always while VoiceOver or Switch Control runs, which need them on
    /// screen to reach them; and always once the viewer `isEmpty`, its last item gone, where no picture is left to
    /// take the tap that shows them again, so the X button is still there to close it.
    static func showsChrome(_ isShown: Bool, assistiveTechnologyRuns: Bool, isEmpty: Bool) -> Bool {
        isShown || assistiveTechnologyRuns || isEmpty
    }

    /// What a tap on the media does: hides the bars or shows them again, and writes it; nothing while VoiceOver or
    /// Switch Control runs.
    static func toggleChrome(_ isShown: Binding<Bool>, assistiveTechnologyRuns: Bool, events: MediaViewerEvents) {
        guard !assistiveTechnologyRuns else { return }
        isShown.wrappedValue.toggle()
        events.chromeToggled(isShown: isShown.wrappedValue)
    }

    /// What a tap on `action` does, for the item at `index`: writes its kind, then runs it.
    static func tap(_ action: MediaViewerAction, index: Int, events: MediaViewerEvents) {
        events.actionTapped(action.kind, index: index)
        action.perform(index)
    }

    /// What closing does: writes how a person closed the viewer, then `onDismiss` runs.
    static func dismiss(_ reason: DismissReason, events: MediaViewerEvents, onDismiss: () -> Void) {
        events.dismissed(reason)
        onDismiss()
    }
}

/// The items a media viewer's pages hold, by their places among the app's items, and the page each one shows on.
struct MediaViewerPages: Equatable {
    /// The places, among the app's items, of those the pages hold, in order.
    let places: [Int]
    /// How many items the app gave.
    private let count: Int

    /// The pages while the item at `selection` among `items` shows: that one alone where it's seen only once, so no
    /// other is a swipe away; else every item but those seen only once, which open only on their own. A selection
    /// outside the items shows the nearest end.
    init(_ items: [MediaViewerItem], showing selection: Int) {
        count = items.count
        guard !items.isEmpty else {
            places = []
            return
        }
        let shown = CarouselLook.shown(selection, count: items.count)
        places = items[shown].access == .viewOnce
            ? [shown]
            : items.indices.filter { items[$0].access != .viewOnce }
    }

    /// The page that shows the item at `place` among the app's items, the nearest end for one outside them; the first
    /// page where none holds it.
    func page(showing place: Int) -> Int {
        places.firstIndex(of: CarouselLook.shown(place, count: count)) ?? 0
    }

    /// The place among the app's items of the item on `page`, the nearest end for a page outside them; 0 without
    /// pages.
    func place(of page: Int) -> Int {
        places.isEmpty ? 0 : places[CarouselLook.shown(page, count: places.count)]
    }

    /// The pages' selection, which follows `selection`, the place of the item showing among the app's items, both
    /// ways: a swipe to a page selects its item, and the app's selection shows its item's page.
    func selection(following selection: Binding<Int>) -> Binding<Int> {
        Binding {
            page(showing: selection.wrappedValue)
        } set: { page in
            selection.wrappedValue = place(of: page)
        }
    }
}

/// An action a media viewer's bottom bar offers on the item showing, keyed by its kind and its place among the app's
/// actions of that kind.
struct MediaViewerOffer: Identifiable {
    /// What keys an offered action: its kind, and its place, from 0, among the app's actions of that kind.
    struct Key: Hashable {
        /// What the action does with an item.
        let kind: MediaViewerAction.Kind
        /// Its place among the app's actions of its kind, from 0.
        let ordinal: Int
    }

    /// What keys its button.
    let id: Key
    /// The app's action.
    let action: MediaViewerAction
}

/// Which item's caption shows whole: the one whose caption a person last showed whole, so the caption of any other item
/// a person swipes to starts cut, as each caption does the first time it shows.
struct MediaViewerCaptionExpansion: Equatable {
    /// The item whose caption shows whole; nil while every caption shows cut.
    private(set) var item: MediaViewerItem.ID?

    /// Whether the caption of the item `id` shows whole.
    func isWhole(_ id: MediaViewerItem.ID) -> Bool {
        item == id
    }

    /// Shows the caption of the item `id` whole, or cuts it again.
    mutating func set(_ isWhole: Bool, for id: MediaViewerItem.ID) {
        if isWhole {
            item = id
        } else if item == id {
            item = nil
        }
    }
}

/// A media viewer's lengths: its tokens over the theme's.
struct MediaViewerMetrics: Hashable {
    /// The padding inside its bars.
    let padding: CGFloat
    /// The space between the parts of a bar.
    let spacing: CGFloat

    /// The metrics of a media viewer with `tokens` in `theme`.
    init(_ tokens: MediaViewerTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.small)
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
    }
}

/// What a media viewer writes to the log, under "ui.media-viewer": that it showed, each page it rests on, the bars
/// hidden and shown, each small picture tapped in a gallery's strip, each action tapped, by its kind, and how it
/// closed. Positions and kinds only, never an item's words, its identifier or what it shows.
struct MediaViewerEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.media-viewer"

    /// Events written to `log`, under the media viewer's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The viewer showed, on the item at `index` of `count`.
    func shown(index: Int, count: Int) {
        log.notice("shown index=\(index) count=\(count)")
    }

    /// The pages came to rest on the item at `index`.
    func page(index: Int) {
        log.debug("page index=\(index)")
    }

    /// A tap hid the bars, or showed them again.
    func chromeToggled(isShown: Bool) {
        log.info("chromeToggled shown=\(isShown)")
    }

    /// A person tapped the small picture of the item at `index` in a gallery's strip.
    func thumbnailTapped(index: Int) {
        log.info("thumbnailTapped index=\(index)")
    }

    /// A person tapped an action of `kind` on the item at `index`.
    func actionTapped(_ kind: MediaViewerAction.Kind, index: Int) {
        log.info("actionTapped kind=\(name: kind) index=\(index)")
    }

    /// A person closed the viewer, as `reason` says.
    func dismissed(_ reason: MediaViewerLook.DismissReason) {
        log.notice("dismissed reason=\(name: reason)")
    }
}
