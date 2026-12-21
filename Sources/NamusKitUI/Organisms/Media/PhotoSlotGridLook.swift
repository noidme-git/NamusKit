import NamusKitCore
import SwiftUI

/// What a photo slot grid shows and does, worked out from its photos: its slots, what each photo offers, the words
/// it reads, and what each action changes and writes.
enum PhotoSlotGridLook {
    /// One place in the grid.
    enum Slot: Hashable {
        /// The photo at this place among the photos.
        case photo(Int)
        /// The one place that adds a photo: the first after the photos, while there's room for more.
        case add
        /// A place still free past the one that adds: drawn as a frame, so people see how many more fit, and read as
        /// nothing.
        case empty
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

    /// The grid's slots for `count` photos with room for `maximum`: the photos, then the one that adds, then the rest
    /// empty. Photos past the most still show, with no slot that adds.
    static func slots(count: Int, maximum: Int) -> [Slot] {
        let count = max(count, 0)
        let photos = (0..<count).map(Slot.photo)
        let free = maximum - count
        guard free > 0 else { return photos }
        return photos + [.add] + Array(repeating: .empty, count: free - 1)
    }

    /// The places in the grid of the empty slots among `slots`: what each is known by, since it shows nothing else.
    static func emptyPlaces(in slots: [Slot]) -> [Int] {
        slots.indices.filter { slots[$0] == .empty }
    }

    /// What the photo at `index` offers, in its menu's order: to be the main one when the grid marks one and it isn't,
    /// to move either way where there's room, to be hidden or shown when the grid offers it, to try its upload again
    /// once it failed or stopped, and to be removed.
    static func actions(
        at index: Int,
        in photos: [PhotoSlotGrid.Photo],
        marksMain: Bool,
        offersConcealing: Bool
    ) -> [Action] {
        guard photos.indices.contains(index) else { return [] }
        var actions: [Action] = []
        if marksMain && index > 0 {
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

    /// What a dragged photo carries: the `scope` of the grid it's dragged from, a name of its own no other grid shares,
    /// so only that grid takes it, and its place there; never its identifier, so a photo dropped in another app gives
    /// it nothing of the person's.
    static func dragItem(at index: Int, scope: String) -> String {
        "\(dragPrefix)\(scope):\(index)"
    }

    /// A grid's scope for the photos dragged from it: a new random name, kept as long as the grid is.
    static func newDragScope() -> String {
        UUID().uuidString
    }

    /// The place of the photo `items` carry from the grid whose scope is `scope`, from ``dragItem(at:scope:)``; nil
    /// when they carry none of that grid's, such as a photo dragged from another grid or text from another app.
    static func draggedIndex(in items: [String], scope: String) -> Int? {
        let prefix = "\(dragPrefix)\(scope):"
        return items.lazy.compactMap { item -> Int? in
            guard item.hasPrefix(prefix), let index = Int(item.dropFirst(prefix.count)), index >= 0 else {
                return nil
            }
            return index
        }.first
    }

    /// Moves the photo `items` carry to the place `index` of the photo it's dropped on, and writes it; false, changing
    /// nothing, when they carry no photo of the grid whose scope is `scope`, or it's dropped on itself.
    static func drop(
        _ items: [String],
        scope: String,
        onto index: Int,
        photos: Binding<[PhotoSlotGrid.Photo]>,
        events: PhotoSlotGridEvents
    ) -> Bool {
        guard let from = draggedIndex(in: items, scope: scope),
              photos.wrappedValue.indices.contains(from),
              photos.wrappedValue.indices.contains(index),
              from != index else {
            return false
        }
        events.reordered(from: from, to: index)
        move(from: from, to: index, in: photos)
        return true
    }

    /// Runs the app's action for the slot that adds, and writes it.
    static func add(events: PhotoSlotGridEvents, onAdd: () -> Void) {
        events.addTapped()
        onAdd()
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

    /// "Add Photo": the slot that adds a photo.
    static var addWords: LocalizedStringResource {
        LocalizedStringResource(
            "Add Photo",
            bundle: #bundle,
            comment: "The button in the first free place among a profile's or a listing's photos: adds a photo there."
        )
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

    /// The symbol on the slot that adds.
    static let addSymbol = "plus"

    /// What VoiceOver reads of the photo at `index` of `count`: "Photo", then its place, whether it's the main one
    /// and whether it's hidden from others, with `actions` offered by name.
    static func photoAccessibility(
        index: Int,
        count: Int,
        photo: PhotoSlotGrid.Photo,
        isMain: Bool,
        actions: [Action]
    ) -> ViewAccessibility {
        var parts = [Text(PositionWords.ofTotal(index + 1, count))]
        if isMain {
            parts.append(Text(mainWords))
        }
        if photo.isConcealed {
            parts.append(Text(hiddenWords))
        }
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(.kit(ContentKind.photoWords)),
            value: SpokenList.joined(parts).map { .given($0) },
            actions: actions.map { ViewAccessibility.NamedAction(.kit(words(of: $0)), runs: $0) }
        )
    }

    /// What VoiceOver reads of the slot that adds: "Add Photo", a button.
    static let addAccessibility = ViewAccessibility(
        element: .ignoringParts,
        label: .words(.kit(addWords)),
        minimumHitSide: HitArea.minimumSize
    )

    /// Where a dragged photo's place starts, so the grid tells its own drags from any other words dropped on it.
    private static let dragPrefix = "photo-slot:"

    /// Moves the photo at `from` to the place `to`, the others closing up around it.
    private static func move(from origin: Int, to destination: Int, in photos: Binding<[PhotoSlotGrid.Photo]>) {
        guard photos.wrappedValue.indices.contains(origin), photos.wrappedValue.indices.contains(destination) else {
            return
        }
        let photo = photos.wrappedValue.remove(at: origin)
        photos.wrappedValue.insert(photo, at: destination)
    }
}

/// What a photo slot grid writes to the log, under "ui.photo-slot-grid": each action with the place of the photo it
/// changed, never the photo, its identifier or its picture.
struct PhotoSlotGridEvents {
    /// The log category photo slot grids write under.
    static let category = "ui.photo-slot-grid"

    private let log: Log

    /// Events written to `log`, under the grid's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The slot that adds was tapped.
    func addTapped() {
        log.info("addTapped")
    }

    /// The photo at `slot` was removed.
    func removed(slot: Int) {
        log.info("removed slot=\(slot)")
    }

    /// The photo at `from` moved to `to`.
    func reordered(from origin: Int, to destination: Int) {
        log.info("reordered from=\(origin) to=\(destination)")
    }

    /// The photo at `slot` became the main one.
    func mainSet(slot: Int) {
        log.info("mainSet slot=\(slot)")
    }

    /// The photo at `slot` was hidden from others, or shown to them again.
    func privacyChanged(slot: Int, isConcealed: Bool) {
        log.info("privacyChanged slot=\(slot) isConcealed=\(isConcealed)")
    }

    /// The upload of the photo at `slot` was tried again.
    func retryTapped(slot: Int) {
        log.info("retryTapped slot=\(slot)")
    }

    /// The upload of the photo at `slot` failed.
    func uploadFailed(slot: Int) {
        log.warning("uploadFailed slot=\(slot)")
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
