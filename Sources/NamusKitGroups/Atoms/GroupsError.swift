/// The errors this kit throws.
///
/// A ``GroupStore`` throws these, and can also rethrow its file store's or secret store's own errors, for example while
/// the device is locked, or the Identity kit's if CryptoKit can't sign or seal, which isn't expected.
public enum GroupsError: Error, Sendable, Hashable {
    /// The data doesn't parse as a group delivery or message: it's cut short, damaged, or another kind of data. A
    /// ``GroupID`` made from bytes or text that aren't an identifier throws it too.
    case malformedData

    /// The data starts with a format version this kit doesn't read, most likely one a newer version of it wrote; or a
    /// group's history holds a change a newer version made that changes who holds the group's key, so this version
    /// won't seal, rotate the key or make any change but leaving until the app is updated.
    case unsupportedVersion

    /// What the store keeps for a group doesn't parse: a file or a key ring is damaged. The store leaves it as it is.
    case malformedStoredData

    /// A seal or a signature didn't check out: the data was changed, it was meant for someone else, or a message's
    /// sender didn't hold its epoch's key.
    case authenticationFailed

    /// The delivery came from someone who isn't a member of its group, before or after its changes: the store keeps
    /// nothing of it. Or the message came from someone who left the group, or was taken out, longer ago than
    /// ``GroupStore/Limits/formerMemberGrace``.
    case senderNotAMember

    /// The store holds no group with this identifier, and the data doesn't start one: it carries changes to a group
    /// without its creation. Ask a member to send the group's history.
    case groupNotFound

    /// You aren't a member of the group: you left it, were taken out of it, or were never in it.
    case notAMember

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

    /// The group's key isn't held by exactly its members, or you don't hold it: apply ``Change/Edit/rotateKey`` and
    /// deliver what it returns, then seal again.
    case keyRotationNeeded

    /// The store holds no key for the message yet. The change that starts its epoch, or its key, may still be on its
    /// way, so the message may open later; if they don't arrive, ask a member to send the group's history.
    ///
    /// Anyone who can read the group's messages in transit can also make ones that throw this: the group's identifier,
    /// the epoch and the key's identifier are readable without the key, and the store can't tell a made-up key
    /// identifier from a rotation still on its way. Keep such messages within bounds: a few per group, dropped once
    /// ``GroupStore/Limits/previousEpochLifetime`` has passed or once ``GroupStore/open(_:)`` throws
    /// ``epochTooOld`` for them.
    case unknownEpoch

    /// The message's key is one you can't have: older than the keys the store keeps, dropped with a change that was
    /// cancelled, or from a time you weren't a member.
    case epochTooOld
}
