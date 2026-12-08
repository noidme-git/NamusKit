import Foundation

/// What went wrong in one of this kit's stores.
///
/// The cases say what happened, whichever store it happened in: the keychain and the disk both report ``locked`` and
/// ``outOfSpace`` the same way, so callers handle a locked device once.
public enum CoreError: Error, Equatable, Sendable {
    /// The data is protected and the device is locked. Try again after the person unlocks it.
    case locked
    /// The app isn't entitled to the keychain it asked for: an access group it isn't a member of, or, on the Mac,
    /// no keychain entitlement at all.
    case missingEntitlement
    /// The device has no room left to save.
    case outOfSpace
    /// The path is empty, starts or ends with a slash, has an empty name in it, or has a name that starts with a dot.
    case invalidPath(String)
    /// The path names a directory where a file is needed, or runs through a file where a directory is needed.
    case pathConflict(String)
    /// The system failed in a way this kit doesn't recognise. The domain and code say how, as an `NSError` would.
    case unexpected(domain: String, code: Int)
}
