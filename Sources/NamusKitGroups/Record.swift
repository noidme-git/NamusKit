import Foundation
import NamusKitIdentity

/// One signed change in a group's history, as its author made it.
///
/// A record names the records its author had seen when making it, its parents, so a group's history is a graph in
/// which "made before" and "made at the same time" can be told apart. Its identifier is the SHA-256 of its bytes, so a
/// record and its place in the history can't be changed without changing its identifier.
struct Record: Sendable {
    /// What a record does.
    enum Body: Sendable, Hashable {
        /// Starts a group. The members are listed in the order they're ranked, the creator first, as an admin.
        case create(nonce: Data, name: String, members: [Member])
        /// Adds someone in a role.
        case add(PublicIdentity, Role)
        /// Takes a member out.
        case remove(Fingerprint)
        /// Makes a member an admin.
        case promote(Fingerprint)
        /// Makes an admin a member again.
        case demote(Fingerprint)
        /// Takes the author out.
        case leave
        /// Renames the group.
        case rename(String)
        /// Starts an epoch whose key matches `commitment`.
        case rotateKey(epoch: UInt64, commitment: Data)
        /// A kind a newer version of this kit makes. It's part of the history, and changes nothing here; a critical
        /// kind (see ``isCritical(kind:)``) also stops this version sealing or rotating the group's key.
        case unknown(kind: UInt8)

        /// Whether a kind byte this version doesn't know marks a critical kind: one that may change who's in the group
        /// or who holds its key, such as a ban. Kinds from 128 up are critical; those below change nothing a store
        /// that doesn't know them relies on.
        static func isCritical(kind: UInt8) -> Bool {
            kind >= 0x80
        }
    }

    /// The record's identifier.
    let id: RecordID
    /// The record's bytes, as it travels and is kept.
    let bytes: Data
    /// The group it belongs to; a creation record's is its own identifier.
    let groupID: GroupID
    /// The records its author had seen that no other record they'd seen followed, in ascending order. A creation record
    /// has none.
    let parents: [RecordID]
    /// The fingerprint of its author.
    let author: Fingerprint
    /// When it was made, in milliseconds since 1970, by its author's clock.
    let milliseconds: Int64
    /// What it does.
    let body: Body
    /// The author's signature.
    let signature: Signature
    /// The bytes the signature covers.
    let signedBytes: Data

    /// When it was made, by its author's clock.
    var date: Date {
        Date(timeIntervalSince1970: TimeInterval(milliseconds) / 1_000)
    }

    /// Whether it starts a group.
    var isCreation: Bool {
        if case .create = body { return true }
        return false
    }

    /// Whether it starts an epoch.
    var isRotation: Bool {
        if case .rotateKey = body { return true }
        return false
    }

    /// The identity that signs it, when the record itself carries it: a creation record's creator.
    var embeddedAuthorIdentity: PublicIdentity? {
        guard case .create(_, _, let members) = body else { return nil }
        return members.first { $0.id == author }?.identity
    }

    /// Whether `identity` made the record's signature.
    func isSigned(by identity: PublicIdentity) -> Bool {
        identity.fingerprint == author && identity.verifyingKey.isValidSignature(signature, for: signedBytes)
    }

    /// The change the record makes, as the app sees it.
    var change: Change? {
        let kind: Change.Kind
        switch body {
        case .create(_, let name, let members): kind = .create(name: GroupName.clean(name), members: members)
        case .add(let identity, let role): kind = .add(identity, role: role)
        case .remove(let target): kind = .remove(target)
        case .promote(let target): kind = .promote(target)
        case .demote(let target): kind = .demote(target)
        case .leave: kind = .leave
        case .rename(let name): kind = .rename(GroupName.clean(name))
        case .rotateKey: kind = .rotateKey
        case .unknown: return nil
        }
        return Change(kind: kind, author: author, date: date)
    }
}

extension Record: Hashable {
    /// Whether two records are the same record: the same bytes, so the same identifier.
    static func == (lhs: Record, rhs: Record) -> Bool {
        lhs.id == rhs.id
    }

    /// Hashes the record's identifier.
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

extension Record.Body {
    /// A creation record's members; empty for any other record.
    var creationMembers: [Member] {
        guard case .create(_, _, let members) = self else { return [] }
        return members
    }
}
