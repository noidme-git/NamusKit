/// What went wrong with something an ``InboxModel`` was asked to do.
///
/// The model writes the underlying error, such as the message store's, to its log; these cases say what the person
/// can be told.
public enum InboxError: Error, Equatable, Sendable {
    /// The conversation is gone: it was removed while the person was looking at it.
    case conversationNotFound
    /// The conversation can't be pinned: as many as ``InboxPolicy/maximumPinnedCount`` are pinned already.
    case pinLimitReached
    /// The folder is gone: it was removed while the person was looking at it.
    case folderNotFound
    /// A folder's name has nothing left in it once spaces are trimmed.
    case invalidFolderName
    /// The message store couldn't save or remove what was asked, such as while the device is locked.
    case storageFailed
}
