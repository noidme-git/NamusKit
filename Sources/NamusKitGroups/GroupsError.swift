/// The errors this kit throws.
///
/// A ``GroupStore`` throws these, and can also rethrow its file store's or secret store's own errors, for example while
/// the device is locked, or the Identity kit's if CryptoKit can't sign or seal, which isn't expected.
public enum GroupsError: Error, Sendable, Hashable {
    /// The data doesn't parse as a group delivery or message: it's cut short, damaged, or another kind of data.
    case malformedData

    /// The data starts with a format version this kit doesn't read, most likely one a newer version of it wrote.
    case unsupportedVersion

    /// What the store keeps for a group doesn't parse: a file or a key ring is damaged. The store leaves it as it is.
    case malformedStoredData

    /// A seal or a signature didn't check out: the data was changed, it was meant for someone else, or a message's
    /// sender didn't hold its epoch's key.
    case authenticationFailed

    /// The store holds no group with this identifier, and the data doesn't start one: it carries changes to a group
    /// without its creation. Ask a member to send the group's records.
    case groupNotFound

    /// You aren't a member of the group: you left it, were taken out of it, or were never in it.
    case notAMember

    /// The store's `acceptsInvitation` refused the group: the member who added you isn't one you take groups from.
    case invitationDeclined

    /// Your role doesn't allow the change: it takes an admin, the member it names ranks above you, or it isn't one you
    /// can make, such as removing yourself instead of leaving.
    case notAllowed

    /// The identity a change adds is a member already, or shares its signing key with one.
    case alreadyAMember

    /// The member a change names isn't in the group.
    case memberNotFound

    /// The change wouldn't change the member's role: promoting an admin, or demoting a member.
    case roleUnchanged

    /// You're the group's only admin: promote someone before you demote yourself.
    case lastAdmin

    /// The group has ``GroupState/maximumMemberCount`` members.
    case groupFull

    /// The group's key isn't held by exactly its members, or you don't hold it: apply ``Change/Kind/rotateKey`` and
    /// deliver what it returns, then seal again.
    case keyRotationNeeded

    /// The store holds no key for the message's epoch yet. Keep the message: the records that start the epoch, or its
    /// key, may still be on their way. If they don't arrive, ask a member to send the group's records.
    case unknownEpoch

    /// The message's epoch is one whose key you can't have: older than the keys the store keeps, or from a time you
    /// weren't a member.
    case epochTooOld
}
