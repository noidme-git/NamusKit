/// Something a person can do with the item a media viewer shows, as its bars offer it.
///
/// A ``MediaViewerModel`` offers only the actions the app turns on, and of those only the ones the item allows, which
/// ``MediaViewerModel/allows(_:)`` tells; the app's ``MediaService`` carries them out. The cases are in the order a bar
/// lists them.
public enum MediaAction: Sendable, Hashable, CaseIterable {
    /// Download the item's file to this device: ``MediaViewerModel/download()``. Offered while the file isn't on the
    /// device, unless the item is concealed.
    case download
    /// Save a copy where the person keeps their photos: ``MediaViewerModel/save()``. Offered once the file is on the
    /// device, unless the item is protected or concealed.
    case save
    /// Hand the file to the share sheet: ``MediaViewerModel/share()``. Offered once the file is on the device, unless
    /// the item is protected or concealed.
    case share
    /// Delete the item, as the app means it: ``MediaViewerModel/delete()``. Ask the person first; it can't be undone.
    case delete
}

extension MediaAction {
    /// The action's name, for logs.
    var logName: String {
        switch self {
        case .download: "download"
        case .save: "save"
        case .share: "share"
        case .delete: "delete"
        }
    }
}
