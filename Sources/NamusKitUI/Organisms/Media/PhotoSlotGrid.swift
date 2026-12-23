import NamusKitCore
import SwiftUI

/// The photos, and the videos where the app takes them, a person puts on their own profile, listing or report, in a
/// grid of slots they add to, put in order, hide from others and remove: the main photo first, then the rest, then a
/// slot that adds each kind the grid takes, saying how many more fit, "12 left", then, while the most fits in two
/// rows, an empty slot for each place left; a grid that takes more ends at the slot that adds. With one place left in
/// a grid that takes photos and videos, one slot adds either, from its menu, so there's never a slot more than the
/// most. A grid that takes any number, given `.max` as its most, counts no places left.
///
/// The app passes the photos as a binding and the most it takes. The grid changes the binding itself as people put a
/// photo first, move one, hide or show one, or remove one; the app saves the order and uploads as the binding changes.
/// A tap on a slot that adds runs the app's `onAdd`, with the kind it adds where the grid takes videos too, such as
/// showing the photo or video picker, and the app appends what was chosen. A video shows its frame, with its length at
/// the bottom leading corner. Each upload shows over its photo until it's complete, with a ring while it moves and Try
/// Again once it fails; `onRetry` gets the photo's identifier to start it again. Stopping an upload takes the photo
/// out, as Remove does: the app stops an upload when its photo leaves the binding. Remove, from the menu or from
/// VoiceOver's actions, takes a photo out at once, without asking first; so that one tap never loses a photo for good,
/// keep the photos as they were and offer Undo, such as a ``Toast`` with an Undo action that puts them back, and delete
/// what the app saved of the photo only once that Undo has gone. A photo dragged from one grid is taken only by that
/// grid, and no other app sees the drag. The app's help, such as what the photos should show, goes under the grid, in
/// the role a form field's help takes; a grid that must have a photo marks each slot that adds with a form field's
/// required mark.
///
/// ```swift
/// PhotoSlotGrid($draft.photos, maximum: 6, offersConcealing: true) {
///     isPickingPhoto = true
/// } onRetry: { id in
///     uploads.retry(id)
/// }
///
/// PhotoSlotGrid(
///     $report.evidence,
///     maximum: 5,
///     accepts: [.photo, .video],
///     help: Text("Show the damage clearly"),
///     isRequired: true
/// ) { kind in
///     picking = kind
/// } onRetry: { id in
///     uploads.retry(id)
/// }
/// ```
///
/// - States: no photos; some, the first marked Main where it's a photo; full, with no slot that adds; a photo
///   uploading, failed or stopped; a photo hidden from others; a video with its length; with help under it; required.
/// - Interactions: a tap on a photo opens its menu: Make Main Photo, on a photo, Move Earlier, Move Later, Hide from
///   Others or Show to Others, Try Again after a failed upload, and Remove. A photo dragged onto another in the same
///   grid takes its place. A tap on a slot that adds runs `onAdd`; on the one slot that adds either kind, it opens a
///   menu of Add Photo and Add video.
///
/// VoiceOver reads each photo as a button, "Photo", with its place, whether it's the main one and whether it's hidden
/// from others, as "Photo, 1 of 4, Main", and each video as "Video" with its length in words first, as "Video, 1
/// minute, 2 seconds, 2 of 4"; its menu's actions are offered by name in the Actions rotor, so moving a photo needs no
/// drag. The upload's control reads after it as its own button, and the slots that add as "Add Photo" and "Add video",
/// or the one that adds either as "Add Photo, Add video", with "required" after them where the grid is, and how many
/// more fit as their value, "12 left". The help reads after the grid. Empty slots are skipped. At accessibility text
/// sizes the photos take one column. Slots fill from the leading edge, so the grid mirrors in right-to-left languages,
/// and Move Earlier's arrow points the reading way back. The columns, the slots' shape and the space between them come
/// from ``PhotoSlotGridTokens``.
///
/// It writes to the log under "ui.photo-slot-grid", at info: each slot that adds tapped, with its kind, and each photo
/// removed, moved, made the main one, hidden or shown, or tried again, with its slot; at warning, each upload that
/// fails, with its slot, once as it fails. Never a photo, its identifier, its picture or a video's length. The upload's
/// control writes its progress, by quarter, and its own taps.
///
/// Don't use it to show someone else's photos, which a profile's photo gallery pages through, or for photos sent in a
/// conversation, which a ``MediaGrid`` shows.
///
/// - Made of: a ``LoadedImage`` in a `Menu` for each photo, a ``Badge`` for the main one, an ``Icon`` on the theme's
///   surface over media for a hidden one, a video's length in a ``DurationText`` on the same surface, a
///   ``TransferOverlay`` for its upload, an ``Icon`` on the field surface for each slot that adds, with the places
///   left in a text role, a button, or a `Menu` where one adds either kind, with a form field's required mark, and the
///   help in a text role.
/// - Used by: ``ReviewComposer``'s photos, and an app's profile, listing and report editors.
public struct PhotoSlotGrid: View {
    /// What a slot that adds puts in the grid.
    public enum Kind: Sendable, Hashable, CaseIterable {
        /// A photo.
        case photo
        /// A video.
        case video
    }

    /// One of the person's photos or videos in the grid.
    public struct Photo: Sendable, Hashable, Identifiable {
        /// What the app finds the photo by. The kit's logs never write it.
        public var id: String
        /// The picture, loaded through the app's image loader: a video's frame.
        public var image: ImageReference
        /// Whether it's a photo or a video, with the video's length where the app has it.
        public var kind: GalleryItem.Kind
        /// Whether other people don't see the photo: the person still sees it, marked.
        public var isConcealed: Bool
        /// How far its upload has got, as the app's upload code reports it.
        public var upload: TransferState

        /// Creates a photo, or a video.
        ///
        /// - Parameters:
        ///   - id: What the app finds the photo by.
        ///   - image: The picture: a video's frame.
        ///   - kind: A photo, the default, or a video with its length.
        ///   - isConcealed: Whether other people don't see it; false by default.
        ///   - upload: How far its upload has got; complete by default.
        public init(
            id: String,
            image: ImageReference,
            kind: GalleryItem.Kind = .photo,
            isConcealed: Bool = false,
            upload: TransferState = .complete
        ) {
            self.id = id
            self.image = image
            self.kind = kind
            self.isConcealed = isConcealed
            self.upload = upload
        }
    }

    @Binding private var photos: [Photo]
    private let maximum: Int
    private let kinds: [Kind]
    private let marksMain: Bool
    private let offersConcealing: Bool
    private let help: Text?
    private let isRequired: Bool
    private let onAdd: (Kind) -> Void
    private let onRetry: (Photo.ID) -> Void

    /// Creates a photo slot grid that adds photos.
    ///
    /// - Parameters:
    ///   - photos: The person's photos, in order, the main one first; the grid changes them as people act on them.
    ///   - maximum: The most photos there may be, or `.max` for any number: the grid shows a slot for each while they
    ///     fit in two rows, else ends at the slot that adds, which says how many more fit, and shows none that adds
    ///     once it's full.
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
        self.init(
            photos,
            maximum: maximum,
            accepts: [.photo],
            marksMain: marksMain,
            offersConcealing: offersConcealing,
            onAdd: { _ in onAdd() },
            onRetry: onRetry
        )
    }

    /// Creates a photo slot grid that adds each kind in `kinds`, from a slot of its own, with the app's help under it.
    ///
    /// - Parameters:
    ///   - photos: The person's photos and videos, in order, the main one first; the grid changes them as people act
    ///     on them.
    ///   - maximum: The most there may be, or `.max` for any number: the grid shows a slot for each while they fit in
    ///     two rows, else ends at the slot that adds, which says how many more fit, and shows none that adds once it's
    ///     full.
    ///   - kinds: What people may add, each from a slot of its own, in this order: photos, videos or both. With one
    ///     place left for both, one slot adds either, from its menu.
    ///   - marksMain: Whether the first is marked as the main one where it's a photo, and other photos offer to take
    ///     its place; true by default.
    ///   - offersConcealing: Whether each offers to be hidden from others, and shown again; false by default.
    ///   - help: The app's words under the grid, such as what the photos should show; none by default.
    ///   - isRequired: Whether the grid must have a photo or a video: each slot that adds is marked, and VoiceOver says
    ///     "required"; false by default.
    ///   - onAdd: What a slot that adds does, given the kind it adds, such as showing the picker for it.
    ///   - onRetry: What trying an upload again does, given the photo's identifier.
    public init(
        _ photos: Binding<[Photo]>,
        maximum: Int,
        accepts kinds: [Kind],
        marksMain: Bool = true,
        offersConcealing: Bool = false,
        help: Text? = nil,
        isRequired: Bool = false,
        onAdd: @escaping (Kind) -> Void,
        onRetry: @escaping (Photo.ID) -> Void
    ) {
        _photos = photos
        self.maximum = maximum
        self.kinds = kinds
        self.marksMain = marksMain
        self.offersConcealing = offersConcealing
        self.help = help
        self.isRequired = isRequired
        self.onAdd = onAdd
        self.onRetry = onRetry
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    /// The name the grid's dragged photos carry, so no other grid takes them.
    @State private var dragScope = PhotoSlotGridLook.newDragScope()

    /// The grid, and the help under it.
    public var body: some View {
        let metrics = PhotoSlotGridMetrics(theme.components.photoSlotGrid, in: theme)
        let events = PhotoSlotGridEvents(log: log)
        let slots = PhotoSlotGridLook.slots(count: photos.count, maximum: maximum, adding: kinds)
        let placesLeft = PhotoSlotGridLook.placesLeft(count: photos.count, maximum: maximum)
        VStack(alignment: .leading, spacing: metrics.spacing) {
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: metrics.spacing), count: metrics.columns),
                spacing: metrics.spacing
            ) {
                // Each photo is known by the app's identifier, so a moved photo keeps its slot's state.
                ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                    photoSlot(photo, at: index, metrics: metrics, events: events)
                }
                ForEach(PhotoSlotGridLook.addSlots(in: slots), id: \.self) { kinds in
                    PhotoSlotAdd(
                        kinds: kinds,
                        isRequired: isRequired,
                        placesLeft: placesLeft,
                        metrics: metrics,
                        events: events,
                        onAdd: onAdd
                    )
                }
                // An empty slot shows only where it is, so its place in the grid is all it is.
                ForEach(PhotoSlotGridLook.emptyPlaces(in: slots), id: \.self) { _ in
                    PhotoSlotFrame(metrics: metrics)
                        .viewAccessibility(.hidden)
                }
            }
            if let help {
                help
                    .textRole(theme.components.formField.resolvedHelpTextRole)
                    .fixedSize(horizontal: false, vertical: true)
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
        let isMain = PhotoSlotGridLook.isMain(at: index, in: photos, marksMain: marksMain)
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
                .draggable(PhotoSlotDrag(scope: dragScope, photoID: photo.id))
                .dropDestination(for: PhotoSlotDrag.self) { drags, _ in
                    // Whether it moved a photo is for the grid's tests; the drop's session needs no answer.
                    _ = PhotoSlotGridLook.drop(drags, scope: dragScope, onto: photo.id, photos: $photos, events: events)
                }
            PhotoSlotMarks(isMain: isMain, isConcealed: photo.isConcealed, kind: photo.kind, padding: metrics.spacing)
                .allowsHitTesting(false)
            // Always in place, though it draws nothing once the upload is complete: it hears the upload complete,
            // which it writes, and announces where a person acted on it.
            TransferOverlay(
                photo.upload,
                direction: .upload,
                onStart: { perform(.retry, on: photo.id, events: events) },
                onCancel: { perform(.remove, on: photo.id, events: events) },
                onRetry: { perform(.retry, on: photo.id, events: events) }
            )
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

    /// Runs `action` on the photo `id`, changing the photos and writing it.
    private func perform(_ action: PhotoSlotGridLook.Action, on id: Photo.ID, events: PhotoSlotGridEvents) {
        PhotoSlotGridLook.perform(action, on: id, photos: $photos, events: events, onRetry: onRetry)
    }
}

/// The marks over a photo in its slot: "Main" at the leading top corner of the main photo, the hidden mark at the
/// trailing one of a photo others don't see, and a video's length at the leading bottom corner. VoiceOver hears each
/// in the photo's value instead.
private struct PhotoSlotMarks: View {
    let isMain: Bool
    let isConcealed: Bool
    let kind: GalleryItem.Kind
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
            if case .video(let length?) = kind {
                VideoLengthMark(length: length)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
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
