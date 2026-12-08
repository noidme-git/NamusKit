/// The errors this kit throws.
///
/// Reading invites and making QR codes throw only these, as typed throws. A ``ContactStore`` throws these too, and can
/// also rethrow its file store's own errors, for example while the device is locked, or Identity's if CryptoKit can't
/// sign or seal, which isn't expected.
public enum ContactsError: Error, Sendable, Hashable {
    /// The link isn't an invite link of this format: its scheme, host or path differ, it has a user, a password or a
    /// port, or there's nothing after its `#`.
    case notAnInviteLink

    /// The invite's bytes don't parse: they're cut short or damaged.
    case malformedInvite

    /// The message doesn't parse: it's cut short or damaged, or it isn't a contacts message.
    case malformedMessage

    /// The stored contacts don't parse: the file is damaged. The store leaves it as it is.
    case malformedStoredData

    /// The data starts with a format version this kit doesn't read, most likely one a newer version of it wrote.
    ///
    /// Invites, messages and the stored contacts start with a version, so an app can tell this apart from damaged
    /// data and ask the person to update.
    case unsupportedVersion

    /// A signature or a seal didn't check out: the invite or message was changed, it isn't from the identity it names,
    /// or it was meant for someone else.
    case authenticationFailed

    /// The invite's expiration date has passed.
    case expired

    /// The profile's app data is longer than ``Profile/maximumAppDataLength``.
    case appDataTooLong

    /// CryptoKit couldn't sign the invite. Not expected with a valid key.
    case signingFailed

    /// The text is too long for a QR code: more than about 2,300 bytes at error correction level M.
    case tooLongForQRCode

    /// Core Image or Core Graphics couldn't draw the QR code, for example short of memory. Not expected.
    case drawingFailed

    /// The identity is your own: you can't ask, accept, block or add yourself, and a message from yourself means
    /// nothing.
    case ownIdentity

    /// You blocked them. Unblock them before you ask them.
    case blocked

    /// There's nothing to act on: no pending request from them, or to them, or no contact with that ID.
    case notFound

    /// The store blocks as many identities as its limit allows. Unblock someone first: the store never makes room by
    /// quietly unblocking someone else.
    case blockListFull
}
