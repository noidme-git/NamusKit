import Foundation

/// What went wrong in this kit: in one of its stores, or in a step of a data wipe.
///
/// The cases say what happened, whichever store it happened in: the keychain and the disk both report
/// ``deviceLocked`` and ``outOfSpace`` the same way, so callers handle a locked device once.
public enum CoreError: Error, Equatable, Sendable {
    /// The data is protected and the device is locked. Try again after the person unlocks it.
    case deviceLocked
    /// The system refused access, and unlocking the device won't change that: a file locked against changes, a
    /// directory the app may not write to, or, on the Mac, a sandbox or privacy setting.
    case permissionDenied
    /// The app isn't entitled to the keychain it asked for: an access group it isn't a member of, or, on the Mac,
    /// no keychain entitlement at all.
    case missingEntitlement
    /// The device has no room left to save.
    case outOfSpace
    /// The path is empty, starts or ends with a slash, has an empty name in it, or has a name that starts with a dot.
    case invalidPath(String)
    /// The path names a directory where a file is needed, or runs through a file where a directory is needed.
    case pathConflict(String)
    /// The work ran past its time limit and was given up on, such as a step of a data wipe.
    case timedOut
    /// The system failed in a way this kit doesn't recognise. The domain and code say how, as an `NSError` would.
    case unexpected(domain: String, code: Int)
}

extension CoreError: LoggableError {
    /// The case and, for ``unexpected(domain:code:)``, the domain and code that say how the system failed, such as
    /// `CoreError.unexpected NSOSStatusErrorDomain -25300`. Paths are left out, as their names can be personal.
    public var logDescription: String {
        switch self {
        case .unexpected(let domain, let code): "CoreError.unexpected \(domain) \(code)"
        default: ErrorSummary.name(of: self)
        }
    }
}
