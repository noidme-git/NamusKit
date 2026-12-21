import NamusKitCore
import SwiftUI

/// The photos a person puts on their own profile or listing, in a grid of slots they add to, put in order, hide from
/// others and remove: the main photo first, then the rest, then one slot that adds, then empty slots up to the most
/// there may be.
///
/// The app passes the photos as a binding and the most it takes. The grid changes the binding itself as people put a
/// photo first, move one, hide or show one, or remove one; the app saves the order and uploads as the binding changes.
/// A tap on the slot that adds runs the app's `onAdd`, such as showing the photo picker, and the app appends what was
/// chosen. Each photo's upload shows over it until it's complete, with a ring while it moves and Try Again once it
/// fails; `onRetry` gets the photo's identifier to start it again. Stopping an upload takes the photo out, as Remove
/// does: the app stops an upload when its photo leaves the binding. Remove, from the menu or from VoiceOver's actions,
/// takes a photo out at once, without asking first; so that one tap never loses a photo for good, keep the photos as
/// they were and offer Undo, such as a ``Toast`` with an Undo action that puts them back, and delete what the app
/// saved of the photo only once that Undo has gone. A photo dragged from one grid is taken only by that grid.
///
/// ```swift
/// PhotoSlotGrid($draft.photos, maximum: 6, offersConcealing: true) {
///     isPickingPhoto = true
/// } onRetry: { id in
///     uploads.retry(id)
/// }
/// ```
///
/// - States: no photos; some, the first marked Main; full, with no slot that adds; a photo uploading, failed or
///   stopped; a photo hidden from others.
/// - Interactions: a tap on a photo opens its menu: Make Main Photo, Move Earlier, Move Later, Hide from Others or
///   Show to Others, Try Again after a failed upload, and Remove. A photo dragged onto another in the same grid takes
///   its place. A tap on the slot that adds runs `onAdd`.
///
/// VoiceOver reads each photo as a button, "Photo", with its place, whether it's the main one and whether it's hidden
/// from others, as "Photo, 1 of 4, Main"; its menu's actions are offered by name in the Actions rotor, so moving a
/// photo needs no drag. The upload's control reads after it as its own button, and the slot that adds as "Add Photo".
/// Empty slots are skipped. At accessibility text sizes the photos take one column. Slots fill from the leading edge,
/// so the grid mirrors in right-to-left languages, and Move Earlier's arrow points the reading way back. The columns,
/// the slots' shape and the space between them come from ``PhotoSlotGridTokens``.
///
/// It writes to the log under "ui.photo-slot-grid", at info: the slot that adds tapped, and each photo removed,
/// moved, made the main one, hidden or shown, or tried again, with its slot; at warning, each upload that fails, with
/// its slot, once as it fails. Never a photo, its identifier or its picture. The upload's control writes its progress,
/// by quarter, and its own taps.
///
/// Don't use it to show someone else's photos, which a profile's photo gallery pages through, or for photos sent in a
/// conversation, which a ``MediaGrid`` shows.
///
/// - Made of: a ``LoadedImage`` in a `Menu` for each photo, a ``Badge`` for the main one, an ``Icon`` on the theme's
///   surface over media for a hidden one, a ``TransferOverlay`` for its upload, and an ``Icon`` on the field surface
///   for the slot that adds.
/// - Used by: ``ReviewComposer``'s photos, and an app's profile and listing editors.
public struct PhotoSlotGrid: View {
    /// One of the person's photos in the grid.
    public struct Photo: Sendable, Hashable, Identifiable {
        /// What the app finds the photo by. The kit's logs never write it.
        public var id: String
        /// The picture, loaded through the app's image loader.
        public var image: ImageReference
        /// Whether other people don't see the photo: the person still sees it, marked.
        public var isConcealed: Bool
        /// How far its upload has got, as the app's upload code reports it.
        public var upload: TransferState

        /// Creates a photo.
        ///
        /// - Parameters:
        ///   - id: What the app finds the photo by.
        ///   - image: The picture.
        ///   - isConcealed: Whether other people don't see it; false by default.
        ///   - upload: How far its upload has got; complete by default.
        public init(id: String, image: ImageReference, isConcealed: Bool = false, upload: TransferState = .complete) {
            self.id = id
            self.image = image
            self.isConcealed = isConcealed
            self.upload = upload
        }
    }

    @Binding private var photos: [Photo]
    private let maximum: Int
    private let marksMain: Bool
    private let offersConcealing: Bool
    private let onAdd: () -> Void
    private let onRetry: (Photo.ID) -> Void

    /// Creates a photo slot grid.
    ///
    /// - Parameters:
    ///   - photos: The person's photos, in order, the main one first; the grid changes them as people act on them.
    ///   - maximum: The most photos there may be: the grid shows a slot for each, and none that adds once it's full.
    ///   - marksMain: Whether the first photo is marked as the main one, and others offer to take its place; true by
    ///     default.
    ///   - offersConcealing: Whether each photo offers to be hidden from others, and shown again; false by default.
    ///   - onAdd: What the slot that adds does, such as showing the photo picker.
    ///   - onRetry: What trying a photo's upload again does, given the photo's identifier.
    public init(
        _ photos: Binding<[Photo]>,
        maximum: Int,
        marksMain: Bool = true,
        offersConcealing: Bool = false,
        onAdd: @escaping () -> Void,
        onRetry: @escaping (Photo.ID) -> Void
    ) {
        _photos = photos
        self.maximum = maximum
        self.marksMain = marksMain
        self.offersConcealing = offersConcealing
        self.onAdd = onAdd
        self.onRetry = onRetry
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    /// The name the grid's dragged photos carry, so no other grid takes them.
    @State private var dragScope = PhotoSlotGridLook.newDragScope()

    /// The grid.
    public var body: some View {
        let metrics = PhotoSlotGridMetrics(theme.components.photoSlotGrid, in: theme)
        let events = PhotoSlotGridEvents(log: log)
        let slots = PhotoSlotGridLook.slots(count: photos.count, maximum: maximum)
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: metrics.spacing), count: metrics.columns),
            spacing: metrics.spacing
        ) {
            // Each photo is known by the app's identifier, so a moved photo keeps its slot's state.
            ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                photoSlot(photo, at: index, metrics: metrics, events: events)
            }
            if slots.contains(.add) {
                addSlot(metrics: metrics, events: events)
            }
            // An empty slot shows only where it is, so its place in the grid is all it is.
            ForEach(PhotoSlotGridLook.emptyPlaces(in: slots), id: \.self) { _ in
                slotFrame(metrics: metrics)
                    .viewAccessibility(.hidden)
            }
        }
        .onChange(of: photos) { old, new in
            for slot in PhotoSlotGridLook.failedSlots(from: old, to: new) {
                events.uploadFailed(slot: slot)
            }
        }
    }

    /// The photo at `index`: its picture, which opens its menu, with the main photo's badge, a hidden one's mark and
    /// its upload over it; dragged onto another, it takes that one's place.
    private func photoSlot(
        _ photo: Photo,
        at index: Int,
        metrics: PhotoSlotGridMetrics,
        events: PhotoSlotGridEvents
    ) -> some View {
        let actions = PhotoSlotGridLook.actions(
            at: index,
            in: photos,
            marksMain: marksMain,
            offersConcealing: offersConcealing
        )
        let isMain = marksMain && index == 0
        let accessibility = PhotoSlotGridLook.photoAccessibility(
            index: index,
            count: photos.count,
            photo: photo,
            isMain: isMain,
            actions: actions
        )
        return ZStack {
            menu(photo, actions: actions, metrics: metrics, events: events)
                .viewAccessibility(accessibility) { (action: PhotoSlotGridLook.Action) in
                    perform(action, on: photo.id, events: events)
                }
                .draggable(PhotoSlotGridLook.dragItem(at: index, scope: dragScope))
                .dropDestination(for: String.self) { items, _ in
                    // Whether it moved a photo is for the grid's tests; the drop's session needs no answer.
                    _ = PhotoSlotGridLook.drop(items, scope: dragScope, onto: index, photos: $photos, events: events)
                }
            PhotoSlotMarks(isMain: isMain, isConcealed: photo.isConcealed, padding: metrics.spacing)
                .allowsHitTesting(false)
            if photo.upload != .complete {
                TransferOverlay(
                    photo.upload,
                    direction: .upload,
                    onStart: { perform(.retry, on: photo.id, events: events) },
                    onCancel: { perform(.remove, on: photo.id, events: events) },
                    onRetry: { perform(.retry, on: photo.id, events: events) }
                )
            }
        }
    }

    /// The photo's picture in its slot, as a menu of `actions`: Remove in danger's colour.
    private func menu(
        _ photo: Photo,
        actions: [PhotoSlotGridLook.Action],
        metrics: PhotoSlotGridMetrics,
        events: PhotoSlotGridEvents
    ) -> some View {
        let shape = theme.corners.shape(for: .card)
        return Menu {
            ForEach(actions, id: \.self) { action in
                Button(role: action == .remove ? .destructive : nil) {
                    perform(action, on: photo.id, events: events)
                } label: {
                    Label {
                        Text(PhotoSlotGridLook.words(of: action))
                    } icon: {
                        Image(systemName: PhotoSlotGridLook.systemImage(of: action))
                    }
                }
            }
        } label: {
            Color.clear
                .aspectRatio(metrics.aspectRatio, contentMode: .fit)
                .overlay {
                    LoadedImage(photo.image)
                }
                .clipShape(shape)
                .contentShape(shape)
        }
        .menuStyle(.button)
        .buttonStyle(MarkButtonStyle(focusShape: shape))
        .menuIndicator(.hidden)
    }

    /// The slot that adds a photo: a plus on the field surface, which runs the app's `onAdd`.
    private func addSlot(metrics: PhotoSlotGridMetrics, events: PhotoSlotGridEvents) -> some View {
        let shape = theme.corners.shape(for: .card)
        return Button {
            PhotoSlotGridLook.add(events: events, onAdd: onAdd)
        } label: {
            slotFrame(metrics: metrics)
                .overlay {
                    Icon(systemImage: PhotoSlotGridLook.addSymbol, coloring: .accent, textStyle: .title2)
                }
                .contentShape(shape)
        }
        .buttonStyle(MarkButtonStyle(focusShape: shape))
        .viewAccessibility(PhotoSlotGridLook.addAccessibility)
    }

    /// A slot's frame: the slots' shape on the field surface, in the card's corners.
    private func slotFrame(metrics: PhotoSlotGridMetrics) -> some View {
        Color.clear
            .aspectRatio(metrics.aspectRatio, contentMode: .fit)
            .surface(.field, in: theme.corners.shape(for: .card))
    }

    /// Runs `action` on the photo `id`, changing the photos and writing it.
    private func perform(_ action: PhotoSlotGridLook.Action, on id: Photo.ID, events: PhotoSlotGridEvents) {
        PhotoSlotGridLook.perform(action, on: id, photos: $photos, events: events, onRetry: onRetry)
    }
}

/// The marks over a photo in its slot: "Main" at the leading top corner of the main photo, and the hidden mark at the
/// trailing one of a photo others don't see. VoiceOver hears both in the photo's value instead.
private struct PhotoSlotMarks: View {
    let isMain: Bool
    let isConcealed: Bool
    let padding: CGFloat

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        ZStack(alignment: .top) {
            if isMain {
                Badge(Text(PhotoSlotGridLook.mainWords))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if isConcealed {
                Icon(systemImage: PhotoSlotGridLook.hiddenSymbol, coloring: .inherited)
                    .padding(theme.spacing.xxSmall)
                    .surface(.overlayOnMedia, in: Circle())
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .viewAccessibility(.hidden)
    }
}

#Preview("Photo slot grid") {
    @Previewable @State var photos = [
        PhotoSlotGrid.Photo(id: "beach", image: ImageReference(id: "beach")),
        PhotoSlotGrid.Photo(id: "hills", image: ImageReference(id: "hills"), isConcealed: true),
        PhotoSlotGrid.Photo(id: "river", image: ImageReference(id: "river"), upload: .transferring(progress: 0.4))
    ]
    ThemesPreview {
        PhotoSlotGrid($photos, maximum: 6, offersConcealing: true, onAdd: {}, onRetry: { _ in })
            .frame(width: 360)
    }
}
