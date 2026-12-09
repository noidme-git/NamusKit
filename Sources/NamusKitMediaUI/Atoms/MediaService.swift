import Foundation

/// What the media screens do with the app's media, in the app's own terms: download a file, save a copy, hand over a
/// file to share, and remove an item from this device.
///
/// The app implements it over wherever it keeps media and however it moves it, and a ``MediaViewerModel`` calls it as
/// the person acts, from the main actor: make each method do its work elsewhere, as an actor's or a network call's
/// would. Every method gets the item as the viewer shows it, and is called only for an action the item allows, so a
/// item that doesn't allow export never reaches ``saveCopy(of:)`` or ``fileURL(for:)``, nor a concealed one
/// ``download(_:progress:)``.
///
/// ```swift
/// actor GalleryMedia: MediaService {
///     func download(_ item: MediaItem, progress: @escaping @Sendable (Double) -> Void) async throws {
///         try await transfers.fetch(item.id, reporting: progress)
///     }
///
///     func saveCopy(of item: MediaItem) async throws {
///         let file = try files.url(for: item.id)
///         try await PHPhotoLibrary.shared().performChanges {
///             let request = PHAssetCreationRequest.forAsset()
///             request.addResource(with: item.kind == .video ? .video : .photo, fileURL: file, options: nil)
///         }
///     }
///
///     func fileURL(for item: MediaItem) async throws -> URL {
///         try files.url(for: item.id)
///     }
///
///     func remove(_ item: MediaItem) async throws {
///         try await store.removeMedia(item.id)
///     }
/// }
/// ```
///
/// Throw what explains a failure: the viewer keeps it in its ``MediaViewerModel/failure`` for the screen to tell the
/// person, and its log writes only the error's type and case, or its domain and code.
public protocol MediaService: Sendable {
    /// Downloads the item's file to this device, reporting how far it has got.
    ///
    /// The viewer cancels the task when the person cancels the download or the viewer closes: stop, and throw
    /// `CancellationError`. An app whose downloads should go on without the viewer runs them in its own transfer code,
    /// and returns once the file is here.
    ///
    /// - Parameters:
    ///   - item: The item to download.
    ///   - progress: Takes how much has arrived, from 0 to 1, from any thread, as often as is useful; the viewer shows
    ///     only steps of a percent or more.
    /// - Throws: Why the file couldn't be downloaded, or `CancellationError` when the task is cancelled.
    func download(_ item: MediaItem, progress: @escaping @Sendable (Double) -> Void) async throws

    /// Saves a copy of the item where the person keeps their photos, such as the photo library.
    ///
    /// - Throws: Why the copy couldn't be saved, such as the person not letting the app add photos.
    func saveCopy(of item: MediaItem) async throws

    /// The item's file on this device, for the share sheet.
    ///
    /// - Throws: Why the file can't be shared, such as it having gone from the device.
    func fileURL(for item: MediaItem) async throws -> URL

    /// Removes the item from this device alone: its file, and the app's record of it here. Others keep their copies.
    ///
    /// - Throws: Why it couldn't be removed. The viewer keeps showing it.
    func remove(_ item: MediaItem) async throws
}
