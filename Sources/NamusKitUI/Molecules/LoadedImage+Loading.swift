import NamusKitCore
import SwiftUI

/// A preview a loaded image loaded, with the identifier of the reference it came from.
struct LoadedPreview {
    /// The preview reference's identifier.
    let id: String
    /// The preview.
    let image: Image

    /// `loaded` where it's the preview `preview` names, else nil: a view that keeps its identity while its preview
    /// changes, such as a reused row or a pager's page, drops the last image's preview rather than show it, even
    /// under a lock.
    static func kept(_ loaded: LoadedPreview?, for preview: ImageReference?) -> LoadedPreview? {
        guard let loaded, let preview, loaded.id == preview.id else { return nil }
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

/// How a loaded image loads, what it's clipped to, and what VoiceOver hears of it.
enum LoadedImageLook {
    /// The shape a loaded image with `tokens` in `theme` clips the image, its placeholders and its preview to: the
    /// theme's card shape, or a rectangle where the tokens turn that off. Either way nothing drawn for it shows past
    /// its frame, such as the shadow under a placeholder's card surface where the theme shows height.
    static func clipShape(_ tokens: LoadedImageTokens, in theme: ResolvedTheme) -> SurfaceShape {
        tokens.isClipped ?? true ? theme.corners.shape(for: .card) : .rectangle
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
