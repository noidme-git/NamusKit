import NamusKitCore
import SwiftUI
import UniformTypeIdentifiers

/// What a photo slot grid shows and does, worked out from its photos: its slots, what each photo offers, the words
/// it reads, and what each action changes and writes.
enum PhotoSlotGridLook {
    /// One place in the grid.
    enum Slot: Hashable {
        /// The photo or video at this place among them.
        case photo(Int)
        /// A place that adds, after the photos, while there's room for one more: the one kind it adds at a tap, a place
        /// for each kind the grid takes; or, where fewer places are left than kinds, every kind it takes, each from
        /// its menu, so the grid never shows more places than its most.
        case add([PhotoSlotGrid.Kind])
        /// A place still free past the one that adds, while the most fits in two standard rows: drawn as a frame, so
        /// people see how many more fit, and read as nothing.
        case empty
    }

    /// How many standard rows of places a grid may fill with empty slots: past that, it ends at the slot that adds.
    static let emptyRowsShown = 2

    /// Whether a grid that takes `maximum` shows an empty slot for each place left: only while the most fits in
    /// ``emptyRowsShown`` rows of the standard columns, six at three columns, so a long grid ends at the slot that
    /// adds. It's decided on the standard columns, not the ones drawn, so a grid of six keeps its frames at
    /// accessibility sizes, where it has one column.
    static func showsEmptySlots(maximum: Int) -> Bool {
        maximum <= PhotoSlotGridMetrics.standardColumns * emptyRowsShown
    }

    /// What people can do to one photo, from its menu or from VoiceOver's Actions rotor.
    enum Action: CaseIterable, Hashable, Sendable {
        /// Moves the photo first, where the main photo goes.
        case makeMain
        /// Moves the photo one place earlier.
        case moveEarlier
        /// Moves the photo one place later.
        case moveLater
        /// Hides the photo from other people.
        case conceal
        /// Shows the hidden photo to other people again.
        case reveal
        /// Tries the photo's upload again, after it failed or stopped.
        case retry
        /// Takes the photo out of the grid.
        case remove
    }

    /// The grid's slots for `count` photos with room for `maximum`: the photos, then one that adds each of `kinds`,
    /// once each, in their order, then, where ``showsEmptySlots(maximum:)``, the rest empty: one slot for each place.
    /// Where fewer places are left than kinds, such as one place for photos and videos, one slot adds any of them, so
    /// either may fill it. Photos past the most still show, with no slot that adds.
    static func slots(count: Int, maximum: Int, adding kinds: [PhotoSlotGrid.Kind] = [.photo]) -> [Slot] {
        let count = max(count, 0)
        let photos = (0..<count).map(Slot.photo)
        let free = maximum - count
        guard free > 0 else { return photos }
        let kinds = kinds.reduce(into: [PhotoSlotGrid.Kind]()) { kinds, kind in
            if !kinds.contains(kind) {
                kinds.append(kind)
            }
        }
        let adds: [Slot] = kinds.isEmpty ? [] : kinds.count <= free ? kinds.map { .add([$0]) } : [.add(kinds)]
        let empties = showsEmptySlots(maximum: maximum) ? free - adds.count : 0
        return photos + adds + Array(repeating: .empty, count: empties)
    }

    /// The places in the grid of the empty slots among `slots`: what each is known by, since it shows nothing else.
    static func emptyPlaces(in slots: [Slot]) -> [Int] {
        slots.indices.filter { slots[$0] == .empty }
    }

    /// Whether the item at `index` among `photos` is the main photo, marked so where the grid `marksMain`: the first,
    /// where it's a photo; a video first is no main photo.
    static func isMain(at index: Int, in photos: [PhotoSlotGrid.Photo], marksMain: Bool) -> Bool {
        marksMain && index == 0 && photos.first.map { !$0.kind.isVideo } == true
    }

    /// What the photo at `index` offers, in its menu's order: to be the main one when the grid marks one, it's a photo
    /// and it isn't the main one already, to move either way where there's room, to be hidden or shown when the grid
    /// offers it, to try its upload again once it failed or stopped, and to be removed.
    static func actions(
        at index: Int,
        in photos: [PhotoSlotGrid.Photo],
        marksMain: Bool,
        offersConcealing: Bool
    ) -> [Action] {
        guard photos.indices.contains(index) else { return [] }
        var actions: [Action] = []
        if marksMain && index > 0 && !photos[index].kind.isVideo {
            actions.append(.makeMain)
        }
        if index > 0 {
            actions.append(.moveEarlier)
        }
        if index < photos.count - 1 {
            actions.append(.moveLater)
        }
        if offersConcealing {
            actions.append(photos[index].isConcealed ? .reveal : .conceal)
        }
        if canRetry(photos[index].upload) {
            actions.append(.retry)
        }
        actions.append(.remove)
        return actions
    }

    /// Whether an upload in `state` can be tried again: it failed, or it stopped.
    static func canRetry(_ state: TransferState) -> Bool {
        switch state {
        case .failed, .cancelled: true
        case .notStarted, .waiting, .transferring, .complete: false
        }
    }

    /// Runs `action` on the photo `id` names, changing `photos` as it says, and writes it with the photo's place:
    /// nothing when no photo has that identifier any more.
    static func perform(
        _ action: Action,
        on id: PhotoSlotGrid.Photo.ID,
        photos: Binding<[PhotoSlotGrid.Photo]>,
        events: PhotoSlotGridEvents,
        onRetry: (PhotoSlotGrid.Photo.ID) -> Void
    ) {
        guard let index = photos.wrappedValue.firstIndex(where: { $0.id == id }) else { return }
        switch action {
        case .makeMain:
            events.mainSet(slot: index)
            move(from: index, to: 0, in: photos)
        case .moveEarlier:
            events.reordered(from: index, to: index - 1)
            move(from: index, to: index - 1, in: photos)
        case .moveLater:
            events.reordered(from: index, to: index + 1)
            move(from: index, to: index + 1, in: photos)
        case .conceal, .reveal:
            events.privacyChanged(slot: index, isConcealed: action == .conceal)
            photos.wrappedValue[index].isConcealed = action == .conceal
        case .retry:
            events.retryTapped(slot: index)
            onRetry(id)
        case .remove:
            events.removed(slot: index)
            photos.wrappedValue.remove(at: index)
        }
    }

    /// A grid's scope for the photos dragged from it: a new random name, kept as long as the grid is.
    static func newDragScope() -> String {
        UUID().uuidString
    }

    /// Moves the photo `drags` carry to the place of the photo `target` it's dropped on, both found among the photos as
    /// they are at the drop, and writes it; false, changing nothing, when they carry no photo of the grid whose scope
    /// is `scope`, such as one dragged from another grid, the photo is no longer there, or it's dropped on itself.
    static func drop(
        _ drags: [PhotoSlotDrag],
        scope: String,
        onto target: PhotoSlotGrid.Photo.ID,
        photos: Binding<[PhotoSlotGrid.Photo]>,
        events: PhotoSlotGridEvents
    ) -> Bool {
        let current = photos.wrappedValue
        guard let drag = drags.first(where: { $0.scope == scope }),
              let origin = current.firstIndex(where: { $0.id == drag.photoID }),
              let destination = current.firstIndex(where: { $0.id == target }),
              origin != destination else {
            return false
        }
        events.reordered(from: origin, to: destination)
        move(from: origin, to: destination, in: photos)
        return true
    }

    /// The places of the photos in `new` whose upload failed since `old`: each once, as it fails.
    static func failedSlots(from old: [PhotoSlotGrid.Photo], to new: [PhotoSlotGrid.Photo]) -> [Int] {
        new.indices.filter { index in
            guard new[index].upload == .failed else { return false }
            return old.first { $0.id == new[index].id }?.upload != .failed
        }
    }

    /// The words of `action` in a photo's menu and in VoiceOver's Actions rotor.
    static func words(of action: Action) -> LocalizedStringResource {
        switch action {
        case .makeMain:
            LocalizedStringResource(
                "Make Main Photo",
                bundle: #bundle,
                comment: "A menu item on a photo on a profile or a listing: makes it the first, main photo."
            )
        case .moveEarlier:
            LocalizedStringResource(
                "Move Earlier",
                bundle: #bundle,
                comment: "A menu item on a photo on a profile or a listing: moves it one place earlier."
            )
        case .moveLater:
            LocalizedStringResource(
                "Move Later",
                bundle: #bundle,
                comment: "A menu item on a photo on a profile or a listing: moves it one place later."
            )
        case .conceal:
            LocalizedStringResource(
                "Hide from Others",
                bundle: #bundle,
                comment: "A menu item on a photo on a person's profile: other people no longer see it."
            )
        case .reveal:
            LocalizedStringResource(
                "Show to Others",
                bundle: #bundle,
                comment: "A menu item on a profile's photo hidden from other people: shows it to them again."
            )
        case .retry:
            KitWords.tryAgain
        case .remove:
            LocalizedStringResource(
                "photo-slot.remove",
                defaultValue: "Remove",
                bundle: #bundle,
                comment: "A menu item on a photo on a profile or a listing: takes the photo off it."
            )
        }
    }

    /// The symbol beside `action`'s words in a photo's menu.
    static func systemImage(of action: Action) -> String {
        switch action {
        case .makeMain: "star"
        case .moveEarlier: "arrow.backward"
        case .moveLater: "arrow.forward"
        case .conceal: "eye.slash"
        case .reveal: "eye"
        case .retry: "arrow.clockwise"
        case .remove: "trash"
        }
    }

    /// "Main": the badge on the first photo, the one shown first.
    static var mainWords: LocalizedStringResource {
        LocalizedStringResource(
            "photo-slot.main",
            defaultValue: "Main",
            bundle: #bundle,
            comment: "A short badge on the first photo of a profile or a listing: the main photo, the one shown first."
        )
    }

    /// "Hidden from others": what VoiceOver reads of a photo other people don't see.
    static var hiddenWords: LocalizedStringResource {
        LocalizedStringResource(
            "Hidden from others",
            bundle: #bundle,
            comment: "Read by VoiceOver after a photo on a person's profile that other people don't see."
        )
    }

    /// The mark on a photo hidden from others.
    static let hiddenSymbol = "eye.slash.fill"

    /// What VoiceOver reads of the photo or video at `index` of `count`: "Photo" or "Video", then a video's length in
    /// words, its place, whether it's the main one and whether it's hidden from others, with `actions` offered by name.
    static func photoAccessibility(
        index: Int,
        count: Int,
        photo: PhotoSlotGrid.Photo,
        isMain: Bool,
        actions: [Action]
    ) -> ViewAccessibility {
        var parts = [photo.kind.spokenLength].compactMap(\.self)
        parts.append(Text(PositionWords.ofTotal(index + 1, count)))
        if isMain {
            parts.append(Text(mainWords))
        }
        if photo.isConcealed {
            parts.append(Text(hiddenWords))
        }
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(photo.kind.name),
            value: SpokenList.joined(parts).map { .given($0) },
            actions: actions.map { ViewAccessibility.NamedAction(.kit(words(of: $0)), runs: $0) }
        )
    }

    /// Moves the photo at `from` to the place `to`, the others closing up around it.
    private static func move(from origin: Int, to destination: Int, in photos: Binding<[PhotoSlotGrid.Photo]>) {
        guard photos.wrappedValue.indices.contains(origin), photos.wrappedValue.indices.contains(destination) else {
            return
        }
        let photo = photos.wrappedValue.remove(at: origin)
        photos.wrappedValue.insert(photo, at: destination)
    }
}

/// What a photo dragged within its grid carries: the grid's scope, a name of its own no other grid shares, so only
/// that grid takes it, and the photo's identifier, so a drop moves the photo dragged though the photos changed since
/// the drag began. It travels in a content type of its own, never as text, and only the app's own process sees it, so
/// no other app takes it and nothing of the person's leaves the app.
struct PhotoSlotDrag: Codable, Hashable, Transferable {
    /// The scope of the grid the photo is dragged from.
    let scope: String
    /// The dragged photo's identifier.
    let photoID: PhotoSlotGrid.Photo.ID

    /// Its content type: a data type made for it, which no other app declares or reads.
    static let contentType = UTType(mimeType: "application/x-photo-slot-drag", conformingTo: .data) ?? .data

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: contentType)
            .visibility(.ownProcess)
    }
}

/// How a photo slot grid lays out its slots, from its tokens in a theme.
struct PhotoSlotGridMetrics: Hashable {
    /// How many slots sit side by side.
    let columns: Int
    /// A slot's width over its height.
    let aspectRatio: CGFloat
    /// The space between slots, across and down.
    let spacing: CGFloat

    /// A grid's metrics with `tokens` in `theme`: one column at accessibility text sizes, so each photo and its
    /// badge keep room.
    init(_ tokens: PhotoSlotGridTokens, in theme: ResolvedTheme) {
        columns = theme.stacksContent ? 1 : max(tokens.columns ?? Self.standardColumns, 1)
        aspectRatio = tokens.aspectRatio.flatMap { $0 > 0 && $0.isFinite ? $0 : nil } ?? Self.standardAspectRatio
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
    }

    /// Slots side by side when the tokens give none.
    static let standardColumns = 3

    /// A slot's shape when the tokens give none: a portrait photo's.
    static let standardAspectRatio: CGFloat = 3.0 / 4.0
}
