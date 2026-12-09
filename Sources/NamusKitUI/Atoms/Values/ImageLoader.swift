import SwiftUI

/// Loads the images the kit's views show: the one way an image reaches them.
///
/// The kit does no networking and no caching. An app implements a loader over whatever it keeps images in (a server,
/// the photo library, its own cache, an asset catalogue) and puts it in the environment once, at the root of each
/// scene:
///
/// ```swift
/// actor PhotoLoader: ImageLoader {
///     func image(for reference: ImageReference, pixelSize: CGSize) async throws -> Image {
///         let photo = try await cache.photo(id: reference.id, fitting: pixelSize)
///         return Image(decorative: photo, scale: 1)
///     }
/// }
///
/// WindowGroup {
///     ContentView()
///         .imageLoader(loader)
/// }
/// ```
///
/// A loader is a class or an actor: the environment compares it by identity, so one loader made once and handed down
/// never makes the views below it draw again, and the cache it keeps is shared by all of them. Make it once, as a
/// `let` on the app or in `@State`, never in a view's `body`.
///
/// The views call the loader from a task, which SwiftUI cancels when the view goes away or asks for another image:
/// check for cancellation in long work, and throw `CancellationError` when cancelled. Any error the loader throws makes
/// the view show its failed placeholder, and the view logs only the error's summary, never the reference.
public protocol ImageLoader: AnyObject, Sendable {
    /// The image `reference` names, sized for `pixelSize`.
    ///
    /// - Parameters:
    ///   - reference: The image to load.
    ///   - pixelSize: The largest size the view draws the image at, in pixels: its size in points times the display's
    ///     scale. Fetch or decode about this much and no more; the view scales whatever it gets to its frame.
    /// - Returns: The image, drawn by the view at its own size.
    /// - Throws: `CancellationError` when the view no longer needs the image, or the loader's own error when it can't
    ///   load it.
    func image(for reference: ImageReference, pixelSize: CGSize) async throws -> Image
}

extension EnvironmentValues {
    /// The loader the kit's views load images with: the one the nearest `imageLoader(_:)` handed down, or nil where
    /// none did, in which case the views show a placeholder.
    @Entry public var imageLoader: (any ImageLoader)?
}

extension View {
    /// Gives the kit's views below a loader for the images they show.
    ///
    /// Until an app gives one, the views show placeholders. Apply it once, at the root of each scene, and again where a
    /// part of the app loads its images from somewhere else.
    ///
    /// - Made of: an environment value holding the loader.
    /// - Used by: the views below that load the images they show, through `\.imageLoader`.
    ///
    /// - Parameter loader: The loader, made once and kept; see ``ImageLoader``.
    public func imageLoader(_ loader: any ImageLoader) -> some View {
        environment(\.imageLoader, loader)
    }
}
