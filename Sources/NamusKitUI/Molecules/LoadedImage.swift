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
/// and the preview's blur come from ``LoadedImageTokens``.
///
/// It writes to the log under "ui.loaded-image": at debug each load it starts, with the reference's identifier
/// redacted, and how long a load took, in milliseconds, and a preview that didn't load; at warning a load that failed,
/// with the error's summary; at info a person asking to try again; and at notice where no loader was given, so it fell
/// back to a placeholder. Never the reference's label, nor its identifier in the clear, which can name a person.
///
/// Don't load an image yourself and pass it in: give the reference and the loader, so every image loads, fails and
/// stays private the same way.
///
/// - Made of: a ``SkeletonBlock`` marked with `skeleton(_:)`, an ``ImagePlaceholder``, and the loaded `Image`, through
///   `\.imageLoader`.
/// - Used by: an app's product photos, profile photos, thumbnails and media.
public struct LoadedImage: View {
    private let reference: ImageReference?
    private let preview: ImageReference?
    private let contentMode: ContentMode

    /// Creates a loaded image.
    ///
    /// - Parameters:
    ///   - reference: The image to load; nil for one the person may not see yet, which shows a lock.
    ///   - preview: A small image the sender made, shown scaled up and blurred while the full image loads or stays
    ///     hidden; none by default.
    ///   - contentMode: Whether the image fills its frame, cropped, or fits inside it: fills by default.
    public init(_ reference: ImageReference?, preview: ImageReference? = nil, contentMode: ContentMode = .fill) {
        self.reference = reference
        self.preview = preview
        self.contentMode = contentMode
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.imageLoader) private var loader
    @Environment(\.displayScale) private var displayScale
    @EnvironmentLog private var log
    @State private var phase = LoadedImagePhase.loading
    @State private var previewImage: Image?
    @State private var attempt = 0

    /// The image, or what stands for it.
    public var body: some View {
        let tokens = theme.components.loadedImage
        GeometryReader { proxy in
            let size = proxy.size
            content(size: size, tokens: tokens)
                .frame(width: size.width, height: size.height)
                .task(id: LoadedImageRequest(
                    referenceID: reference?.id,
                    previewID: preview?.id,
                    attempt: attempt,
                    pixelSize: LoadedImageRequest.pixelSize(size, scale: displayScale)
                )) {
                    await load(pixelSize: LoadedImageRequest.pixelSize(size, scale: displayScale))
                }
        }
        .clipShape(tokens.isClipped ?? true ? theme.corners.shape(for: .card) : SurfaceShape.rectangle)
    }

    @ViewBuilder
    private func content(size: CGSize, tokens: LoadedImageTokens) -> some View {
        let shown = LoadedImagePhase.shown(phase, hasReference: reference != nil, hasLoader: loader != nil)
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
                blurred(previewImage, size: size, tokens: tokens)
                    .overlay { Icon(systemImage: ConcealedLook.symbol) }
                    .viewAccessibility(ImagePlaceholder.Reason.concealed.accessibility(label: nil))
            } else {
                ImagePlaceholder(.concealed)
            }
        case .empty:
            ImagePlaceholder(.empty, accessibilityLabel: reference?.accessibilityLabel)
        }
    }

    /// `image`, a preview, scaled up to `size` and blurred, the blur kept inside it.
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

    /// Loads the preview, if there is one, then the image, if it may be seen, sized for `pixelSize`.
    private func load(pixelSize: CGSize) async {
        phase = .loading
        let events = LoadedImageEvents(log: log)
        // The preview first, so it shows while the image loads.
        if previewImage == nil, let preview, let loader {
            previewImage = await LoadedImageLook.preview(preview, loader: loader, pixelSize: pixelSize, events: events)
        }
        let loaded = await LoadedImageLook.run(
            reference,
            loader: loader,
            pixelSize: pixelSize,
            stopwatch: Stopwatch(ContinuousClock()),
            events: events
        )
        guard !Task.isCancelled else { return }
        withAnimation(theme.motion.animation(.standard)) {
            phase = loaded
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

/// Where a loaded image is in its load.
enum LoadedImagePhase: Equatable {
    /// It's loading, or about to.
    case loading
    /// It's loaded.
    case loaded(Image)
    /// It failed to load.
    case failed
    /// It may not be seen yet.
    case concealed
    /// There's no loader to load it with.
    case empty

    /// What shows: a lock for an image that may not be seen, with or without a loader; else an empty placeholder where
    /// there's no loader to load it with; else `phase`.
    static func shown(_ phase: LoadedImagePhase, hasReference: Bool, hasLoader: Bool) -> LoadedImagePhase {
        guard hasReference else { return .concealed }
        guard hasLoader else { return .empty }
        return phase
    }
}

/// What a loaded image asks its loader for: loaded again whenever any part changes.
struct LoadedImageRequest: Hashable {
    let referenceID: String?
    let previewID: String?
    let attempt: Int
    let pixelSize: CGSize

    /// A frame of `size` points at `scale`, in whole pixels.
    static func pixelSize(_ size: CGSize, scale: CGFloat) -> CGSize {
        CGSize(width: (size.width * scale).rounded(.up), height: (size.height * scale).rounded(.up))
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(referenceID)
        hasher.combine(previewID)
        hasher.combine(attempt)
        hasher.combine(pixelSize.width)
        hasher.combine(pixelSize.height)
    }
}

/// How a loaded image loads, and what VoiceOver hears of it.
enum LoadedImageLook {
    /// Loads `reference`, if it may be seen, through `loader`, sized for `pixelSize`, writing to `events` what
    /// happened: without a reference, it stays hidden; without a loader, it falls back to a placeholder.
    static func run(
        _ reference: ImageReference?,
        loader: (any ImageLoader)?,
        pixelSize: CGSize,
        stopwatch: Stopwatch,
        events: LoadedImageEvents
    ) async -> LoadedImagePhase {
        guard let reference else { return .concealed }
        guard let loader else {
            events.fellBack()
            return .empty
        }
        return await load(reference, loader: loader, pixelSize: pixelSize, stopwatch: stopwatch, events: events)
    }

    /// Loads `reference` through `loader`, sized for `pixelSize`, writing to `events` the load it starts and how long
    /// it took on `stopwatch`, or its failure; cancelled, it's still loading.
    static func load(
        _ reference: ImageReference,
        loader: any ImageLoader,
        pixelSize: CGSize,
        stopwatch: Stopwatch,
        events: LoadedImageEvents
    ) async -> LoadedImagePhase {
        events.loading(reference)
        do {
            let image = try await loader.image(for: reference, pixelSize: pixelSize)
            events.loaded(after: stopwatch.elapsed)
            return .loaded(image)
        } catch is CancellationError {
            return .loading
        } catch {
            events.loadFailed(error)
            return .failed
        }
    }

    /// Loads the preview `reference` through `loader`; nil, written to `events`, where it fails.
    static func preview(
        _ reference: ImageReference,
        loader: any ImageLoader,
        pixelSize: CGSize,
        events: LoadedImageEvents
    ) async -> Image? {
        do {
            return try await loader.image(for: reference, pixelSize: pixelSize)
        } catch is CancellationError {
            return nil
        } catch {
            events.previewFailed()
            return nil
        }
    }

    /// What a tap on the failed placeholder does: writes it to `events`, then counts another `attempt`, which loads the
    /// image again.
    static func retry(attempt: Binding<Int>, events: LoadedImageEvents) {
        events.retryTapped()
        attempt.wrappedValue += 1
    }

    /// What VoiceOver hears of a loaded image: one element, an image, read by `label`; nothing without one.
    static func imageAccessibility(label: Text?) -> ViewAccessibility {
        guard let label else { return .hidden }
        return .reading(.given(label), traits: .isImage)
    }

    /// What VoiceOver hears of the failed placeholder's button: the placeholder's words, then what activating it does.
    static let retryAccessibility = ViewAccessibility(hint: .kit(LocalizedStringResource(
        "Tries loading it again",
        bundle: #bundle,
        comment: "VoiceOver's hint on an image that failed to load: activating it loads it again."
    )))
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

#Preview("Loaded image") {
    ThemesPreview {
        LoadedImage(ImageReference(id: "photo"))
            .frame(width: 72, height: 96)
        LoadedImage(nil)
            .frame(width: 72, height: 96)
    }
}
