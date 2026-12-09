import NamusKitContacts

/// What went wrong with something a people screen was asked to do, in words the person can be told.
///
/// The screen models write the underlying error, such as the file store's, to their log; these cases say what to
/// tell the person.
public enum PeopleError: Error, Sendable, Hashable, CaseIterable {
    /// The person or the request is gone: removed, answered or expired while the screen showed it.
    case notFound
    /// That's the person themselves: their own invite, or their own identity.
    case ownIdentity
    /// The person blocked them. Unblock them first.
    case blocked
    /// The person blocks as many identities as the app allows. Unblock someone first.
    case blockListFull
    /// The contact's keys aren't verified, and the app shares only contacts whose keys the person checked.
    case notShareable
    /// The link or text isn't one of the app's invite links.
    case notAnInvite
    /// The invite's expiration date has passed: ask for a new one.
    case inviteExpired
    /// The invite is cut short or damaged, was changed, or isn't signed by whoever it names.
    case damagedInvite
    /// A newer version of the app made it: update the app to read it.
    case unsupportedVersion
    /// The invite couldn't be made, as signing it failed, which isn't expected.
    case inviteNotMade
    /// It's done on this device, but the request or acceptance couldn't be handed over for delivery. Doing it again
    /// sends it again.
    case deliveryFailed
    /// What the person has couldn't be read or saved, such as while the device is locked. Try again later.
    case storageFailed

    /// The case that says what `error` means for the person: a ``PeopleError`` as it is, NamusKitContacts' errors by
    /// what they mean, and anything else, such as a file store's error, as ``storageFailed``.
    init(_ error: any Error) {
        if let error = error as? PeopleError {
            self = error
        } else if let error = error as? ContactsError {
            self = PeopleError(error)
        } else {
            self = .storageFailed
        }
    }

    /// The case that says what a NamusKitContacts error means for the person.
    init(_ error: ContactsError) {
        switch error {
        case .notFound: self = .notFound
        case .ownIdentity: self = .ownIdentity
        case .blocked: self = .blocked
        case .blockListFull: self = .blockListFull
        case .notAnInviteLink: self = .notAnInvite
        case .expired: self = .inviteExpired
        case .malformedInvite, .authenticationFailed: self = .damagedInvite
        case .unsupportedVersion: self = .unsupportedVersion
        case .signingFailed, .appDataTooLong, .tooLongForQRCode, .drawingFailed: self = .inviteNotMade
        case .malformedStoredData, .malformedMessage: self = .storageFailed
        }
    }

    /// Whether the screen turned the action down, a warning in the log, rather than failing at it, an error.
    var isRefusal: Bool {
        switch self {
        case .notFound, .ownIdentity, .blocked, .blockListFull, .notShareable, .notAnInvite, .inviteExpired,
             .damagedInvite, .unsupportedVersion:
            true
        case .inviteNotMade, .deliveryFailed, .storageFailed:
            false
        }
    }
}
