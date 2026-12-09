/// Something a person can do with the item a media viewer shows, as its bars offer it.
///
/// A ``MediaViewerModel`` offers only the actions the app turns on, and of those only the ones the item allows, which
/// ``MediaViewerModel/allows(_:)`` tells; the app's ``MediaService`` carries them out. The cases are in the order a bar
/// lists them.
///
/// The words are those of every kit: "remove" is from this device alone, and "delete" is for everyone. A viewer
/// removes; deleting for everyone is decided where the rules for it live, such as whose the media is and how long it
/// may still be deleted: the app deletes it there, as through its conversation's model, then passes the viewer the
/// items left with ``MediaViewerModel/update(_:)``.
public enum MediaAction: Sendable, Hashable, CaseIterable {
    /// Download the item's file to this device: ``MediaViewerModel/download()``. Offered while the file isn't on the
    /// device, unless the item is concealed.
    case download
    /// Save a copy where the person keeps their photos: ``MediaViewerModel/save()``. Offered once the file is on the
    /// device, if the item allows export and isn't concealed.
    case save
    /// Hand the file to the share sheet: ``MediaViewerModel/share()``. Offered once the file is on the device, if the
    /// item allows export and isn't concealed.
    case share
    /// Remove it from this device alone: ``MediaViewerModel/remove()``. Others keep their copies. Offered for every
    /// item, a concealed one too; ask the person first, as it can't be undone.
    case remove
}

extension MediaAction {
    /// The action's name, for logs.
    var logName: String {
        switch self {
        case .download: "download"
        case .save: "save"
        case .share: "share"
        case .remove: "remove"
        }
    }
}
