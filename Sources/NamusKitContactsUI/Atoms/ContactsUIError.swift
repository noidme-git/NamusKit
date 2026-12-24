import NamusKitContacts
import NamusKitModeration

/// What went wrong with something a people screen was asked to do, in words the person can be told.
///
/// The kit's three models share one error, as their actions fail in the same ways. They write the underlying error,
/// such as the file store's, to their log; these cases say what to tell the person.
public enum ContactsUIError: Error, Sendable, Hashable, CaseIterable {
    /// The person or the request is gone: removed, answered or expired while the screen showed it.
    case notFound
    /// That's the person themselves: their own invite, or their own identity.
    case ownIdentity
    /// The person blocked them. Unblock them first.
    case blocked
    /// The person blocks as many people and things as the app's block list allows. Unblock someone first.
    case blockListFull
    /// The contact's keys aren't verified, and the app shares only contacts whose keys the person checked.
    case notShareable
    /// The app keeps no mutes, so nobody can be muted here.
    case mutingUnavailable
    /// The link or text isn't one of the app's invite links.
    case notAnInvite
    /// The invite's expiration date has passed: ask for a new one.
    case inviteExpired
    /// The invite is cut short or damaged, was changed, or isn't signed by whoever it names.
    case malformedInvite
    /// The contact card is cut short or damaged.
    case malformedCard
    /// A newer version of the app made it: update the app to read it.
    case unsupportedVersion
    /// The invite couldn't be made: signing it failed, which isn't expected, or what it would carry is too long for an
    /// invite or for a QR code.
    case inviteNotMade
    /// It's done on this device, but the request or acceptance couldn't be handed over for delivery. A request goes
    /// again when the person asks again; an acceptance reaches the other person when they ask again.
    case deliveryFailed
    /// What the person has couldn't be read or saved, such as while the device is locked. Try again later.
    case storageFailed
    /// What the person has is damaged and can't be read, so trying again won't help. The store leaves it as it is, for
    /// the app to restore or remove.
    case storageDamaged

    /// The case that says what `error` means for the person: a ``ContactsUIError`` as it is, NamusKitContacts' errors
    /// by what they mean, a full block list as ``blockListFull``, and anything else, such as a file store's error, as
    /// ``storageFailed``.
    init(_ error: any Error) {
        if let error = error as? ContactsUIError {
            self = error
        } else if let error = error as? ContactsError {
            self = ContactsUIError(error)
        } else if error as? ModerationError == .listFull {
            self = .blockListFull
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
        case .notAnInviteLink: self = .notAnInvite
        case .expired: self = .inviteExpired
        case .malformedInvite, .authenticationFailed: self = .malformedInvite
        case .unsupportedVersion: self = .unsupportedVersion
        case .signingFailed, .appDataTooLong, .tooLongForQRCode, .drawingFailed: self = .inviteNotMade
        case .malformedStoredData: self = .storageDamaged
        case .malformedMessage: self = .storageFailed
        }
    }

    /// Whether the screen turned the action down, a warning in the log, rather than failing at it, an error.
    var isRefusal: Bool {
        switch self {
        case .notFound, .ownIdentity, .blocked, .blockListFull, .notShareable, .mutingUnavailable, .notAnInvite,
             .inviteExpired, .malformedInvite, .malformedCard, .unsupportedVersion:
            true
        case .inviteNotMade, .deliveryFailed, .storageFailed, .storageDamaged:
            false
        }
    }
}
