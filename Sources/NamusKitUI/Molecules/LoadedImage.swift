import NamusKitCore
import SwiftUI

/// An image loaded through the app's ``ImageLoader``: placeholders while it loads, the image once it's there, a
/// failed placeholder people tap to try again, and a lock while it's hidden.
///
/// It's the one view in the kit that asks the loader for an image. It fills the frame it's given, asks the loader for
/// that size in pixels, and draws the image to fill or fit the frame, clipped to the theme's card shape unless its
/// tokens say otherwise. While it loads it pulses as a placeholder, and VoiceOver reads "Loading"; if it fails it
/// shows the failed placeholder, which a tap, or VoiceOver's activation, loads again. A `nil` reference is an image
/// the person may not see yet: it shows the lock, and the app keeps the image off the device until then. Given a
/// `preview`, a small image the sender made, it shows that, scaled up and blurred, while the full image loads or stays
/// hidden. With no loader in the environment, it shows an empty placeholder. The image fades in in the theme's
/// motion.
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
/// "Hidden", never what it shows. The failed placeholder takes the theme's focus ring under a keyboard. Its clipping
/// and the preview's blur while it loads come from ``LoadedImageTokens``; a hidden image's preview is hidden as all
/// hidden content is, by `concealed(_:label:)`. Once loaded, a new frame size keeps the image showing while a sharper
/// one loads.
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
/// - Used by: an app's product photos, profile photos, thumbnails and media.
public struct LoadedImage: View {
    private let reference: ImageReference?
    private let preview: ImageReference?
    private let contentMode: ContentMode
    private let startStopwatch: @Sendable () -> Stopwatch

    /// Creates a loaded image.
    ///
    /// - Parameters:
    ///   - reference: The image to load; nil for one the person may not see yet, which shows a lock.
    ///   - preview: A small image the sender made, shown scaled up and blurred while the full image loads or stays
    ///     hidden; none by default.
    ///   - contentMode: Whether the image fills its frame, cropped, or fits inside it: fills by default.
    public init(_ reference: ImageReference?, preview: ImageReference? = nil, contentMode: ContentMode = .fill) {
        self.init(reference, preview: preview, contentMode: contentMode, clock: ContinuousClock())
    }

    /// Creates a loaded image that times its loads on `clock`: what a test gives, to read how long a load took.
    init(
        _ reference: ImageReference?,
        preview: ImageReference?,
        contentMode: ContentMode,
        clock: some Clock<Duration>
    ) {
        self.reference = reference
        self.preview = preview
        self.contentMode = contentMode
        startStopwatch = { Stopwatch(clock) }
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.imageLoader) private var loader
    @Environment(\.displayScale) private var displayScale
    @EnvironmentLog private var log
    @State private var phase = LoadedImagePhase.loading
    @State private var loadedPreview: LoadedPreview?
    @State private var attempt = 0
    @State private var lastRequest: LoadedImageRequest?

    /// The image, or what stands for it.
    public var body: some View {
        let tokens = theme.components.loadedImage
        GeometryReader { proxy in
            let size = proxy.size
            let request = LoadedImageRequest(
                referenceID: reference?.id,
                previewID: preview?.id,
                attempt: attempt,
                pixelSize: LoadedImageRequest.pixelSize(size, scale: displayScale)
            )
            content(size: size, tokens: tokens)
                .frame(width: size.width, height: size.height)
                .task(id: request) {
                    await load(request)
                }
        }
        .clipShape(LoadedImageLook.clipShape(tokens, in: theme))
    }

    @ViewBuilder
    private func content(size: CGSize, tokens: LoadedImageTokens) -> some View {
        let shown = LoadedImagePhase.shown(phase, hasReference: reference != nil, hasLoader: loader != nil)
        // Only the preview of this image: one loaded for another, before this view's preview changed, never shows.
        let previewImage = LoadedPreview.kept(loadedPreview, for: preview)?.image
        switch shown {
        case .loaded(let image):
            image
                .resizable()
                .aspectRatio(contentMode: contentMode)
                .frame(width: size.width, height: size.height)
                .viewAccessibility(LoadedImageLook.imageAccessibility(label: reference?.accessibilityLabel))
                .transition(.opacity)
        case .failed:
            LoadedImageRetryButton(label: reference?.accessibilityLabel) {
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
        loadedPreview = LoadedPreview.kept(loadedPreview, for: preview)
        if loadedPreview == nil, let preview, let loader {
            let image = await LoadedImageLook.preview(preview, loader: loader, pixelSize: pixelSize, events: events)
            guard !Task.isCancelled else { return }
            loadedPreview = image.map { LoadedPreview(id: preview.id, image: $0) }
        }
        let loaded = await LoadedImageLook.run(
            reference,
            loader: loader,
            pixelSize: pixelSize,
            stopwatch: startStopwatch(),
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
