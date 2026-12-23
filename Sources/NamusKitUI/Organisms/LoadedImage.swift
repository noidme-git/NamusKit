import NamusKitCore
import SwiftUI

/// An image loaded through the app's ``ImageLoader``: placeholders while it loads, the image once it's there, a
/// failed placeholder people tap to try again, and a lock while it's hidden.
///
/// Its load is the one way the kit asks the loader for an image, which an avatar's `photo(_:)` goes through too. It
/// fills the frame it's given, asks the loader for that size in pixels, and draws the image to fill or fit the frame,
/// clipped to the theme's card shape unless its tokens say otherwise. While it loads it pulses as a placeholder, and
/// VoiceOver reads "Loading"; if it fails it shows the failed placeholder, which a tap, or VoiceOver's activation,
/// loads again. A `nil` reference is an image the person may not see yet: it shows the lock, and the app keeps the
/// image off the device until then. Given a `preview`, a small image the sender made, it shows that, scaled up and
/// blurred, while the full image loads or stays hidden. With no loader in the environment, it shows an empty
/// placeholder. The image fades in in the theme's motion.
///
/// ```swift
/// LoadedImage(product.photo)
///     .frame(width: 160, height: 200)
/// LoadedImage(profile.photo, preview: profile.blurredPreview, contentMode: .fill)
///     .aspectRatio(3 / 4, contentMode: .fit)
/// ```
///
/// VoiceOver reads the image by its reference's label, as an image, and skips one without a label; while it loads,
/// "Loading"; once it fails, the label with "Couldn't load", as a button that "Tries loading it again"; while hidden,
/// "Hidden", never what it shows. The failed placeholder takes the theme's focus ring under a keyboard. Drawn in one
/// of the kit's controls that VoiceOver reads as one element, such as ``MediaThumbnail``'s button, it tells the
/// control where its load is: the control reads the label and the state in its own element, offers "Try Again" as
/// one of its actions, and keeps every tap. Its clipping and the preview's blur while it loads come from
/// ``LoadedImageTokens``; a hidden image's preview is hidden as all hidden content is, by `concealed(_:label:)`. Once
/// loaded, a new frame size keeps the image showing while a sharper one loads; a new reference, as in a reused row,
/// shows loading until its own image is there, never the last one.
///
/// It writes to the log under "ui.loaded-image": at debug each load it starts, with the reference's identifier
/// redacted, and how long a load took, in milliseconds, and a preview that didn't load; at warning a load that failed,
/// with the error's summary; at info a person asking to try again; and at notice where no loader was given, so it fell
/// back to a placeholder. Never the reference's label, nor its identifier in the clear, which can name a person.
///
/// Don't load an image yourself and pass it in: give the reference and the loader, so every image loads, fails and
/// stays private the same way.
///
/// - Made of: a ``SkeletonBlock`` marked with `skeleton(_:)`, an ``ImagePlaceholder``, a preview under
///   `concealed(_:label:)`, and the loaded `Image`, through `\.imageLoader`.
/// - Used by: ``CartRow``, ``LinkCard``, ``LocationCard``'s map,
///   ``DealCard``,
///   ``CaptureControls``' captures,
///   ``DataTable``'s column pictures,
///   ``CollectionCard``,
///   ``ActionTile``'s picture,
///   ``EmptyState``'s illustration,
///   ``CategoryTile``,
///   ``MediaThumbnail``, ``NotificationRow``, ``ProductCard``, ``ProductGallery``,
///   ``MediaViewer``,
///   ``PhotoSlotGrid``,
///   ``BundlePicker``'s strip,
///   ``Turntable``'s first frame after a failure,
///   ``ProfilePhotoGallery``, ``ProfileTile``, ``QuoteBlock``, ``ReviewRow``, ``ShipmentTimeline``'s
///   items, ``SwatchPicker``'s image swatches,
///   ``ThumbnailStrip``,
///   ``ZoomableImage``,
///   ``ThreadRow``'s subject photo,
///   ``SearchSuggestionRow/photo(_:)``, and an app's product photos, profile photos, thumbnails and media.
public struct LoadedImage: View {
    private let reference: ImageReference?
    private let preview: ImageReference?
    private let contentMode: ContentMode
    private let failure: LoadedImageFailure
    private let retries: Int
    private let clip: LoadedImageClip
    private let drawScale: CGFloat
    private let measuresPicture: Bool

    /// Creates a loaded image.
    ///
    /// - Parameters:
    ///   - reference: The image to load; nil for one the person may not see yet, which shows a lock.
    ///   - preview: A small image the sender made, shown scaled up and blurred while the full image loads or stays
    ///     hidden; none by default.
    ///   - contentMode: Whether the image fills its frame, cropped, or fits inside it: fills by default.
    public init(_ reference: ImageReference?, preview: ImageReference? = nil, contentMode: ContentMode = .fill) {
        self.init(reference, preview: preview, contentMode: contentMode, failure: .retry)
    }

    /// Creates a loaded image whose failed load shows as `failure` says: the kit's own views that draw an image inside
    /// a control of theirs show the placeholder alone, so the control keeps every tap. A control that offers to try
    /// again counts its `retries`, each of which loads the image again; none by default. It's clipped as `clip` says:
    /// as the theme's tokens say by default, or to its frame, for a view of the kit's that draws it edge to edge. A
    /// view of the kit's that draws it larger than its frame, as a zoom does, gives the `drawScale` it draws it at, so
    /// the loader is asked for the pixels drawn: its frame's, at 1, by default. Where `measuresPicture`, as a
    /// ``ZoomableImage``'s own picture does, it tells the views around it the size it draws the picture at, through
    /// `LoadedPictureSizeKey`, once the picture shows; no other image measures itself.
    init(
        _ reference: ImageReference?,
        preview: ImageReference? = nil,
        contentMode: ContentMode = .fill,
        failure: LoadedImageFailure,
        retries: Int = 0,
        clip: LoadedImageClip = .themed,
        drawScale: CGFloat = 1,
        measuresPicture: Bool = false
    ) {
        self.reference = reference
        self.preview = preview
        self.contentMode = contentMode
        self.failure = failure
        self.retries = retries
        self.clip = clip
        self.drawScale = drawScale
        self.measuresPicture = measuresPicture
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.imageLoader) private var loader
    @Environment(\.viewClock) private var clock
    @Environment(\.displayScale) private var displayScale
    @EnvironmentLog private var log
    @State private var phase = LoadedImagePhase.loading
    @State private var loadedPreview: KeptImage?
    @State private var attempt = 0
    /// The request whose load reached `phase`: what shows is its phase only while it asks for the image shown.
    @State private var lastRequest: LoadedImageRequest?
    /// The size the loaded picture is drawn at, as last laid out, where it measures it: what it tells the views around
    /// it.
    @State private var pictureSize: CGSize?

    /// The image, or what stands for it.
    public var body: some View {
        let tokens = theme.components.loadedImage
        let scale = displayScale * LoadedImageRequest.drawn(drawScale)
        let hasLoader = loader != nil
        let shown = LoadedImagePhase.shown(phase, reachedFor: lastRequest, reference: reference, hasLoader: hasLoader)
        GeometryReader { proxy in
            let size = proxy.size
            let request = LoadedImageRequest(
                referenceID: reference?.id,
                previewID: preview?.id,
                attempt: attempt + retries,
                pixelSize: LoadedImageRequest.pixelSize(size, scale: scale)
            )
            content(shown, size: size, tokens: tokens)
                .frame(width: size.width, height: size.height)
                .task(id: request) {
                    await load(request)
                }
        }
        .clipShape(LoadedImageLook.clipShape(tokens, clip: clip, in: theme))
        .preference(key: LoadedImageStageKey.self, value: LoadedImageStage(shown))
    }

    /// What shows for the load at `shown`, in a frame of `size`.
    @ViewBuilder
    private func content(_ shown: LoadedImagePhase, size: CGSize, tokens: LoadedImageTokens) -> some View {
        // Only the preview of this image: one loaded for another, before this view's preview changed, never shows.
        let previewImage = KeptImage.kept(loadedPreview, for: preview)?.image
        switch shown {
        case .loaded(let image):
            image
                .resizable()
                .aspectRatio(contentMode: contentMode)
                .modifier(LoadedPictureMeasure(isMeasured: measuresPicture, size: $pictureSize))
                .frame(width: size.width, height: size.height)
                .viewAccessibility(LoadedImageLook.imageAccessibility(label: reference?.accessibilityLabel))
                .transition(.opacity)
        case _ where failure == .blank:
            Color.clear
        case .failed:
            LoadedImageFailed(failure: failure, label: reference?.accessibilityLabel) {
                LoadedImageLook.retry(attempt: $attempt, events: LoadedImageEvents(log: log))
            }
        case .loading:
            if let previewImage {
                blurred(previewImage, size: size, tokens: tokens)
                    .viewAccessibility(SkeletonAccessibility(isLoading: true).loading ?? .hidden)
            } else {
                SkeletonBlock(.rectangle, width: size.width, height: size.height)
                    .skeleton(true)
            }
        case .concealed:
            if let previewImage {
                LoadedImageConcealedPreview(image: previewImage, size: size, contentMode: contentMode)
            } else {
                ImagePlaceholder(.concealed)
            }
        case .empty:
            ImagePlaceholder(.empty, accessibilityLabel: reference?.accessibilityLabel)
        }
    }

    /// `image`, a preview, scaled up to `size` and blurred while the full image loads, the blur kept inside it.
    private func blurred(_ image: Image, size: CGSize, tokens: LoadedImageTokens) -> some View {
        image
            .resizable()
            .aspectRatio(contentMode: contentMode)
            .frame(width: size.width, height: size.height)
            .blur(radius: TokenSafety.length(
                tokens.previewBlurRadius ?? ConcealedLook.blurRadius(isConcealed: true, size: size)
            ))
            .clipped()
    }

    /// Loads the preview, if there is one, then the image, if it may be seen, as `request` asks. Where only its size
    /// changed, the image already loaded stays until the sharper one is there, so it never flashes back to loading.
    private func load(_ request: LoadedImageRequest) async {
        let pixelSize = request.pixelSize
        phase = LoadedImagePhase.starting(phase, request: request, after: lastRequest)
        lastRequest = request
        let events = LoadedImageEvents(log: log)
        // A preview loaded for another image is dropped; then this one's loads first, so it shows while the image does.
        loadedPreview = KeptImage.kept(loadedPreview, for: preview)
        if loadedPreview == nil, let preview, let loader {
            let image = await LoadedImageLook.preview(preview, loader: loader, pixelSize: pixelSize, events: events)
            guard !Task.isCancelled else { return }
            loadedPreview = image.map { KeptImage(id: preview.id, image: $0) }
        }
        let loaded = await LoadedImageLook.run(
            reference,
            loader: loader,
            pixelSize: pixelSize,
            stopwatch: clock.stopwatch(),
            events: events
        )
        guard !Task.isCancelled else { return }
        let shown = LoadedImagePhase.finished(loaded, showing: phase)
        withAnimation(theme.motion.animation(.standard)) {
            phase = shown
        }
    }
}

/// A hidden image's preview: scaled to its frame and hidden as all hidden content is, through
/// `concealed(_:label:)`, which blurs it past recognition and sets the lock, with "Hidden", on the theme's
/// floating-control surface, so the lock reads over any preview in every theme. VoiceOver reads "Hidden", never the
/// preview.
struct LoadedImageConcealedPreview: View {
    /// The preview.
    let image: Image
    /// The image's frame.
    let size: CGSize
    /// Whether the preview fills its frame, cropped, or fits inside it.
    let contentMode: ContentMode

    var body: some View {
        image
            .resizable()
            .aspectRatio(contentMode: contentMode)
            .frame(width: size.width, height: size.height)
            .concealed(true, label: Text(ConcealedLook.hidden))
    }
}

/// What a loaded image is clipped to.
enum LoadedImageClip: Hashable {
    /// The theme's card shape, unless the image's tokens turn that off: an image on its own, or in a card.
    case themed
    /// Its frame, whatever the tokens say: an image a view of the kit's draws edge to edge, such as a zoomable photo,
    /// which the theme's corners would cut into.
    case frame
}

/// What a loaded image shows once its load fails, or, for one that only decorates, in place of the image at all.
enum LoadedImageFailure: Hashable {
    /// The failed placeholder as a button that tries loading it again: an image on its own.
    case retry
    /// The failed placeholder alone, read as the image it stands for: an image drawn inside a control, such as a
    /// pattern's swatch in a picker's button, where a button of its own would take the control's taps.
    case placeholder
    /// Nothing until the image shows: no pulse while it loads, and no mark once it fails or where there's no loader.
    /// For decoration, such as an empty state's illustration, which has nothing to report, and for a picture a control
    /// stands in for with its own symbol until it shows, as an action tile's logo.
    case blank
}

/// A loaded image that failed, as `failure` says: the failed placeholder as a button that tries loading it again, or
/// the placeholder alone, read with the image's label and "Couldn't load".
struct LoadedImageFailed: View {
    /// What the failure shows.
    let failure: LoadedImageFailure
    /// The image's label, from its reference; nil for a decorative image.
    let label: Text?
    /// What a tap on the retry button does: load it again.
    let retry: () -> Void

    var body: some View {
        switch failure {
        case .retry:
            LoadedImageRetryButton(label: label, retry: retry)
        case .placeholder:
            ImagePlaceholder(.failed, accessibilityLabel: label)
        case .blank:
            Color.clear
        }
    }
}

/// A loaded image that failed: the failed placeholder, read with the image's label and "Couldn't load", as a button
/// that tries loading it again, with the theme's focus ring in the card's shape.
struct LoadedImageRetryButton: View {
    /// The image's label, from its reference; nil for a decorative image.
    let label: Text?
    /// What a tap does: load it again.
    let retry: () -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Button(action: retry) {
            ImagePlaceholder(.failed, accessibilityLabel: label)
        }
        .buttonStyle(MarkButtonStyle(focusShape: theme.corners.shape(for: .card)))
        .viewAccessibility(LoadedImageLook.retryAccessibility)
    }
}

/// What a loaded image writes to the log, under "ui.loaded-image": its loads, how long they took, their failures, a
/// person asking to try again, and the fallback where there's no loader. Never the reference.
struct LoadedImageEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.loaded-image"

    /// Events written to `log`, under the loaded image's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A load of `reference` started: its identifier only, redacted.
    func loading(_ reference: ImageReference) {
        log.debug("loading ref=\(redacted: reference.id)")
    }

    /// A load finished after `elapsed`.
    func loaded(after elapsed: Duration) {
        let components = elapsed.components
        let milliseconds = max(components.seconds * 1_000 + components.attoseconds / 1_000_000_000_000_000, 0)
        log.debug("loaded ms=\(milliseconds)")
    }

    /// A load failed with `error`.
    func loadFailed(_ error: any Error) {
        log.warning("loadFailed error=\(error)")
    }

    /// The preview didn't load: the image shows without one.
    func previewFailed() {
        log.debug("previewFailed")
    }

    /// A person asked to try again.
    func retryTapped() {
        log.info("retryTapped")
    }

    /// There's no loader in the environment: an empty placeholder shows.
    func fellBack() {
        log.notice("fallback reason=noLoader")
    }
}

/// The previews' image loader: a symbol for most references, a failure for "failed", and a load that waits an hour
/// for "slow", so each state shows.
private final class PreviewImageLoader: ImageLoader {
    func image(for reference: ImageReference, pixelSize: CGSize) async throws -> Image {
        switch reference.id {
        case "failed":
            throw URLError(.notConnectedToInternet)
        case "slow":
            try await Task.sleep(for: .seconds(3_600))
            return Image(systemName: "photo")
        case "preview":
            return Image(systemName: "person.crop.square.fill")
        default:
            return Image(systemName: "photo.artframe")
        }
    }
}

#Preview("Loaded image") {
    ThemesPreview {
        HStack(spacing: 8) {
            // Loaded, loading, loading over its preview, failed, hidden over its preview, and hidden.
            LoadedImage(ImageReference(id: "photo"))
                .frame(width: 72, height: 96)
            LoadedImage(ImageReference(id: "slow"))
                .frame(width: 72, height: 96)
            LoadedImage(ImageReference(id: "slow"), preview: ImageReference(id: "preview"))
                .frame(width: 72, height: 96)
            LoadedImage(ImageReference(id: "failed"))
                .frame(width: 72, height: 96)
            LoadedImage(nil, preview: ImageReference(id: "preview"))
                .frame(width: 72, height: 96)
            LoadedImage(nil)
                .frame(width: 72, height: 96)
        }
        .imageLoader(PreviewImageLoader())
        // Without a loader: the empty placeholder.
        LoadedImage(ImageReference(id: "photo"))
            .frame(width: 72, height: 96)
    }
}
