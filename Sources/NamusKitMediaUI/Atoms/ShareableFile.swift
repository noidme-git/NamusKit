import Foundation

/// An item's file, ready for the share sheet: what ``MediaViewerModel/share()`` hands the screen.
///
/// The screen shows the system's share sheet for ``url`` while the model holds one, and calls
/// ``MediaViewerModel/endSharing()`` once the sheet closes:
///
/// ```swift
/// .sheet(item: Binding(get: { viewer.sharingFile }, set: { if $0 == nil { viewer.endSharing() } })) { file in
///     ShareSheet(items: [file.url])
/// }
/// ```
///
/// The kit's logs never write its address.
public struct ShareableFile: Sendable, Identifiable, Hashable {
    /// The request's identifier, new each time the person shares.
    public let id: UUID
    /// The item the file holds.
    public let item: MediaItem
    /// The file on this device.
    public let url: URL

    /// A request to share `item`'s file at `url`, with a new identifier.
    init(item: MediaItem, url: URL) {
        id = UUID()
        self.item = item
        self.url = url
    }
}
