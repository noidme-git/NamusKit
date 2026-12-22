import NamusKitCore
import SwiftUI

/// An image a view loaded through the app's loader, such as a loaded image's preview or an avatar's photo, with the
/// identifier of the reference it came from.
struct KeptImage: Equatable {
    /// The identifier of the reference it was loaded for.
    let id: String
    /// The image.
    let image: Image

    /// `loaded` where it's the image `reference` names, else nil: a view that keeps its identity while its reference
    /// changes, such as a reused row or a pager's page, drops the last image rather than show it, even under a lock,
    /// so a row never shows the last person's face or the last item's preview.
    static func kept(_ loaded: KeptImage?, for reference: ImageReference?) -> KeptImage? {
        guard let loaded, let reference, loaded.id == reference.id else { return nil }
        return loaded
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

    /// What shows of `reference`, the image drawn now, with `phase` reached by the load of `request`: a lock for an
    /// image that may not be seen, with or without a loader; else an empty placeholder where there's no loader to load
    /// it with; else `phase` where its load asked for this image, and loading where it asked for another. So a view
    /// that keeps its identity while its reference changes, such as a reused row, never shows the last image, its
    /// failure or its lock for the next, in the update before the next one's load starts; a new size of the same
    /// image keeps it showing.
    static func shown(
        _ phase: LoadedImagePhase,
        reachedFor request: LoadedImageRequest?,
        reference: ImageReference?,
        hasLoader: Bool
    ) -> LoadedImagePhase {
        let current = request?.referenceID == reference?.id ? phase : .loading
        switch LoadedImageStage(current).shown(hasReference: reference != nil, hasLoader: hasLoader) {
        case .concealed: return .concealed
        case .empty: return .empty
        case .loading, .loaded, .failed: return current
        }
    }

    /// What shows as the load for `request` starts, with `phase` showing after the load for `previous`: an image
    /// already loaded stays while a sharper one loads for a new size of the frame, such as after a rotation, so it
    /// doesn't flash back to loading; for anything else, a new image or another attempt, it's loading.
    static func starting(
        _ phase: LoadedImagePhase,
        request: LoadedImageRequest,
        after previous: LoadedImageRequest?
    ) -> LoadedImagePhase {
        guard case .loaded = phase, request.isResize(of: previous) else { return .loading }
        return phase
    }

    /// What shows once a load ends in `outcome`, with `phase` showing while it ran: the outcome, except that an image
    /// already showing stays where the load of a sharper one for a new size failed.
    static func finished(_ outcome: LoadedImagePhase, showing phase: LoadedImagePhase) -> LoadedImagePhase {
        guard case .loaded = phase, outcome == .failed else { return outcome }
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

    /// How many times its frame an image is drawn at, as a view that magnifies it says: `scale`, and never under 1,
    /// since a view never draws it smaller than its frame; 1 for a scale that isn't a number.
    static func drawn(_ scale: CGFloat) -> CGFloat {
        scale.isFinite ? max(scale, 1) : 1
    }

    /// Whether this asks for the same image as `previous`, in the same attempt, only at another size.
    func isResize(of previous: LoadedImageRequest?) -> Bool {
        guard let previous else { return false }
        return referenceID == previous.referenceID && previewID == previous.previewID && attempt == previous.attempt
            && pixelSize != previous.pixelSize
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(referenceID)
        hasher.combine(previewID)
        hasher.combine(attempt)
        hasher.combine(pixelSize.width)
        hasher.combine(pixelSize.height)
    }
}

/// How a loaded image loads, what it's clipped to, and what VoiceOver hears of it.
enum LoadedImageLook {
    /// The shape a loaded image with `tokens` in `theme`, clipped as `clip` says, clips the image, its placeholders and
    /// its preview to: the theme's card shape, or a rectangle where the tokens turn that off or the image is clipped to
    /// its frame. Either way nothing drawn for it shows past its frame, such as the shadow under a placeholder's card
    /// surface where the theme shows height.
    static func clipShape(
        _ tokens: LoadedImageTokens,
        clip: LoadedImageClip = .themed,
        in theme: ResolvedTheme
    ) -> SurfaceShape {
        clip == .themed && (tokens.isClipped ?? true) ? theme.corners.shape(for: .card) : .rectangle
    }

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
    /// it took on `stopwatch`, or its failure; cancelled, it's still loading, however the loader reports it.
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
        } catch {
            guard !AwaitedWork.wasCancelled(error) else { return .loading }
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
        } catch {
            if !AwaitedWork.wasCancelled(error) {
                events.previewFailed()
            }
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
