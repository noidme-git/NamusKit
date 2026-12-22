import Foundation
import NamusKitIdentity

/// Data a ``GroupStore`` made for one member's store: the records of a group's changes, and the group's key when they
/// need it, sealed so only that member can open it.
///
/// Deliver ``data`` to the person whose public identity is ``recipient``, over any transport, and have their app pass
/// it to its store's ``GroupStore/receive(_:)``. Nobody else can read it: the records inside name the group's members,
/// and the key opens its messages. A copy delivered twice changes nothing the second time.
public struct Delivery: Sendable, Hashable {
    /// Who to deliver the data to.
    public let recipient: PublicIdentity

    /// The sealed data.
    public let data: Data

    /// Creates a delivery, for example for a test of the code that sends them.
    public init(recipient: PublicIdentity, data: Data) {
        self.recipient = recipient
        self.data = data
    }
}

/// A message of a group, opened: what was sent, by whom, under which epoch's key.
///
/// ``GroupStore/open(_:)`` returns it only after checking the sender's signature and that the sender held the epoch's
/// key. The sender may have left the group since, a short while ago: a message can arrive late (see
/// ``GroupStore/Limits/formerMemberGrace``).
public struct GroupMessage: Sendable, Hashable {
    /// The group it was sent to.
    public let groupID: GroupID

    /// The epoch whose key sealed it.
    public let epoch: UInt64

    /// Who sent and signed it.
    public let sender: PublicIdentity

    /// What was sent.
    public let content: Data

    /// Creates an opened message, for example for a preview.
    public init(groupID: GroupID, epoch: UInt64, sender: PublicIdentity, content: Data) {
        self.groupID = groupID
        self.epoch = epoch
        self.sender = sender
        self.content = content
    }
}
