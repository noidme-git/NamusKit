import Foundation
import NamusKitIdentity
import NamusKitWire

/// How a ``ContactStore`` keeps its state in its file: a format version as a LEB128 varint (1), then a JSON document.
///
/// Readers ignore JSON keys they don't know, so a later version can add fields older ones skip; a change older readers
/// must not miss takes a new version, which they refuse rather than overwrite. A record whose keys don't parse, for
/// example one a stricter version of the Identity kit refuses, is left out, so one bad record can't make every
/// contact unreadable; the next save writes the file without it.
enum StoredContacts {
    /// The versions of the stored format.
    enum Version: UInt8, Sendable {
        /// The first.
        case first = 1
    }

    /// The envelope that labels the JSON with its version.
    static let envelope = EnvelopeFormat<Version>()

    /// `state` as the file's bytes.
    static func encode(_ state: ContactStoreState) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = try encoder.encode(Document(state))
        return try envelope.encode(json, version: .first)
    }

    /// The state in a file's bytes.
    ///
    /// - Throws: ``ContactsError/unsupportedVersion`` if a newer version of this kit wrote it, and
    ///   ``ContactsError/malformedStoredData`` if it doesn't parse.
    static func decode(_ data: Data) throws(ContactsError) -> ContactStoreState {
        let contents: VersionedEnvelope<Version>
        do {
            contents = try envelope.decode(data)
        } catch {
            throw .malformedStoredData
        }
        guard case .known(.first, let json) = contents else { throw .unsupportedVersion }
        do {
            return try JSONDecoder().decode(Document.self, from: json).state
        } catch {
            throw .malformedStoredData
        }
    }

    /// The JSON document.
    struct Document: Codable {
        var contacts: [StoredContact]
        var requests: [StoredRequest]
        var handled: [StoredHandledRequest]
        var blocked: [Data]

        init(_ state: ContactStoreState) {
            contacts = state.contacts.values
                .sorted { ($0.dateAdded, $0.id) < ($1.dateAdded, $1.id) }
                .map(StoredContact.init)
            requests = state.requests.map(StoredRequest.init)
            handled = state.handled
                .map { key, forgetDate in
                    StoredHandledRequest(
                        sender: key.sender.rawRepresentation,
                        messageID: key.messageID,
                        forgetDate: forgetDate
                    )
                }
                .sorted { ($0.forgetDate, $0.messageID.uuidString) < ($1.forgetDate, $1.messageID.uuidString) }
            blocked = state.blocked.map(\.rawRepresentation)
        }

        /// The state the document holds, leaving out records that don't parse.
        var state: ContactStoreState {
            var state = ContactStoreState()
            for record in contacts {
                guard let contact = record.contact else { continue }
                state.contacts[contact.id] = contact
            }
            // At most one pending request with each person, as the store keeps them.
            var requestIDs = Set<Fingerprint>()
            state.requests = requests.compactMap(\.request).filter { requestIDs.insert($0.id).inserted }
            for record in handled {
                guard let sender = try? Fingerprint(rawRepresentation: record.sender) else { continue }
                state.handled[.init(sender: sender, messageID: record.messageID)] = record.forgetDate
            }
            var blockedKeys = Set<Fingerprint>()
            state.blocked = blocked.compactMap { try? Fingerprint(rawRepresentation: $0) }
                .filter { blockedKeys.insert($0).inserted }
            return state
        }
    }

    /// A stored contact.
    struct StoredContact: Codable {
        var publicIdentity: Data
        var name: String?
        var appData: Data?
        var nickname: String?
        var isVerified: Bool
        var dateAdded: Date

        init(_ contact: Contact) {
            publicIdentity = contact.publicIdentity.rawRepresentation
            name = contact.profile.name
            appData = contact.profile.appData
            nickname = contact.nickname
            isVerified = contact.isVerified
            dateAdded = contact.dateAdded
        }

        /// The contact, or nil if its public identity doesn't parse.
        var contact: Contact? {
            guard let identity = try? PublicIdentity(rawRepresentation: publicIdentity) else { return nil }
            return Contact(
                publicIdentity: identity,
                profile: Profile(name: name, appData: appData),
                nickname: nickname,
                isVerified: isVerified,
                dateAdded: dateAdded
            )
        }
    }

    /// A stored pending request.
    struct StoredRequest: Codable {
        /// `incoming` or `outgoing`.
        var direction: String
        var publicIdentity: Data
        var name: String?
        var appData: Data?
        var date: Date
        /// The invite's signed bytes.
        var invite: Data?
        var messageID: UUID
        var sentDate: Date
        var verifiesContact: Bool

        init(_ request: ContactRequest) {
            direction = request.direction == .incoming ? "incoming" : "outgoing"
            publicIdentity = request.publicIdentity.rawRepresentation
            name = request.profile.name
            appData = request.profile.appData
            date = request.date
            invite = request.invite?.encoded
            messageID = request.messageID
            sentDate = request.sentDate
            verifiesContact = request.verifiesContact
        }

        /// The request, or nil if its direction or public identity doesn't parse. An invite that doesn't parse is
        /// left out; the request stands without it.
        var request: ContactRequest? {
            let direction: ContactRequest.Direction
            switch self.direction {
            case "incoming": direction = .incoming
            case "outgoing": direction = .outgoing
            default: return nil
            }
            guard let identity = try? PublicIdentity(rawRepresentation: publicIdentity) else { return nil }
            return ContactRequest(
                direction: direction,
                publicIdentity: identity,
                profile: Profile(name: name, appData: appData),
                date: date,
                invite: invite.flatMap { try? Invite.decode($0) },
                messageID: messageID,
                sentDate: sentDate,
                verifiesContact: verifiesContact
            )
        }
    }

    /// A request message already handled.
    struct StoredHandledRequest: Codable {
        var sender: Data
        var messageID: UUID
        var forgetDate: Date
    }
}
