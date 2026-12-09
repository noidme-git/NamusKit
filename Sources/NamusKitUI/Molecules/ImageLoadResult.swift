import SwiftUI

/// What asking the app's ``ImageLoader`` for an image came to: the one place the kit's views call the loader, so each
/// view that shows a loaded image treats a missing loader, a cancelled load and a failure alike.
///
/// It sits with the molecules because only they load images: atoms take an image that's already loaded, and the
/// loading molecules (a loaded image, a loaded avatar) are the ones that call it.
enum ImageLoadResult: Sendable {
    /// The loader gave the image.
    case loaded(Image)
    /// The loader failed with `error`.
    case failed(any Error)
    /// The load was cancelled, as SwiftUI cancels a view's task when it goes away or asks for another image.
    case cancelled
    /// No loader was given, so nothing could load the image.
    case noLoader

    /// Loads `reference`, sized for `pixelSize`, with `loader`.
    static func load(
        _ reference: ImageReference,
        pixelSize: CGSize,
        with loader: (any ImageLoader)?
    ) async -> ImageLoadResult {
        guard let loader else { return .noLoader }
        do {
            let image = try await loader.image(for: reference, pixelSize: pixelSize)
            return Task.isCancelled ? .cancelled : .loaded(image)
        } catch is CancellationError {
            return .cancelled
        } catch {
            return Task.isCancelled ? .cancelled : .failed(error)
        }
    }
}
