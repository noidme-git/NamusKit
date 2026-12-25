import Foundation
import NamusKitIdentity
import NamusKitWire

/// How a ``ContactStore`` keeps its state in its file: a format version as a LEB128 varint (2), then a JSON document.
///
/// Readers ignore JSON keys they don't know, so a later version can add fields older ones skip; a change older readers
/// must not miss takes a new version, which they refuse rather than overwrite. A record whose keys don't parse, for
/// example one a stricter version of the Identity kit refuses, is left out, so one bad record can't make every
/// contact unreadable; the next save writes the file without it.
enum StoredContacts {
    /// The versions of the stored format.
    enum Version: UInt8, Sendable {
        /// The first, which also kept the fingerprints the person blocked. It's still read, and they're left behind:
        /// the app's block list keeps them now.
        case first = 1
        /// The second, written now: the first without the blocked fingerprints, which a reader of the first can't do
        /// without, so it refuses this one as newer rather than as damaged.
        case second = 2
    }

    /// The envelope that labels the JSON with its version.
    static let envelope = EnvelopeFormat<Version>()

    /// `state` as the file's bytes.
    static func encode(_ state: ContactStoreState) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = try encoder.encode(Document(state))
        return try envelope.encode(json, version: .second)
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
        // The second holds what the first did, but the blocked fingerprints, which go unread.
        guard case .known(_, let json) = contents else { throw .unsupportedVersion }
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
        var handled: [StoredMessage]
        var sent: [StoredSentRequest]

        init(_ state: ContactStoreState) {
            contacts = state.contacts.values
                .sorted { ($0.dateAdded, $0.id) < ($1.dateAdded, $1.id) }
                .map { StoredContact($0, profileDate: state.profileDates[$0.id]) }
            requests = state.requests.map(StoredRequest.init)
            let handledRequests = state.handledRequests.map { person, request in
                StoredMessage(
                    key: ContactStoreState.MessageKey(person: person, kind: .request, requestID: request.requestID),
                    forgetDate: request.forgetDate
                )
            }
            let handledAcceptances = state.handledAcceptances.map { StoredMessage(key: $0.key, forgetDate: $0.value) }
            handled = (handledRequests + handledAcceptances)
                .sorted { ($0.forgetDate, $0.requestID.uuidString) < ($1.forgetDate, $1.requestID.uuidString) }
            sent = state.sent
                .map { StoredSentRequest(key: $0.key, request: $0.value) }
                .sorted { ($0.messageDate, $0.requestID.uuidString) < ($1.messageDate, $1.requestID.uuidString) }
        }

        /// The state the document holds, leaving out records that don't parse.
        var state: ContactStoreState {
            var state = ContactStoreState()
            for record in contacts {
                guard let contact = record.contact else { continue }
                state.contacts[contact.id] = contact
                state.profileDates[contact.id] = record.profileDate
            }
            // At most one pending request with each person, as the store keeps them.
            var requestIDs = Set<Fingerprint>()
            state.requests = requests.compactMap(\.request).filter { requestIDs.insert($0.id).inserted }
            for record in handled {
                guard let key = record.key else { continue }
                switch key.kind {
                case .request:
                    // The newest of each person's, should a file hold more than one.
                    let newest = state.handledRequests[key.person]
                    if let newest, newest.forgetDate > record.forgetDate { continue }
                    state.handledRequests[key.person] = .init(requestID: key.requestID, forgetDate: record.forgetDate)
                case .acceptance:
                    state.handledAcceptances[key] = record.forgetDate
                }
            }
            for record in sent {
                guard let person = try? Fingerprint(rawRepresentation: record.recipient) else { continue }
                let key = ContactStoreState.MessageKey(person: person, kind: .request, requestID: record.requestID)
                state.sent[key] = .init(messageDate: record.messageDate, isAnswered: record.isAnswered)
            }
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
        /// When the message their profile came in was sent, by their clock; nil if it didn't come in one.
        var profileDate: Date?

        init(_ contact: Contact, profileDate: Date?) {
            publicIdentity = contact.publicIdentity.rawRepresentation
            name = contact.profile.name
            appData = contact.profile.appData
            nickname = contact.nickname
            isVerified = contact.isVerified
            dateAdded = contact.dateAdded
            self.profileDate = profileDate
        }

        /// The contact, or nil if its public identity doesn't parse.
        var contact: Contact? {
            guard let identity = try? PublicIdentity(rawRepresentation: publicIdentity) else { return nil }
            return Contact(
                publicIdentity: identity,
                profile: Profile(stored: name, appData: appData),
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
        var messageDate: Date
        var sendDate: Date
        var verifiesContact: Bool

        init(_ request: ContactRequest) {
            direction = request.direction == .incoming ? "incoming" : "outgoing"
            publicIdentity = request.publicIdentity.rawRepresentation
            name = request.profile.name
            appData = request.profile.appData
            date = request.date
            invite = request.invite?.rawRepresentation
            messageID = request.messageID
            messageDate = request.messageDate
            sendDate = request.sendDate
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
                profile: Profile(stored: name, appData: appData),
                date: date,
                invite: invite.flatMap { try? Invite.decode($0) },
                messageID: messageID,
                messageDate: messageDate,
                sendDate: sendDate,
                verifiesContact: verifiesContact
            )
        }
    }

    /// A message already handled.
    struct StoredMessage: Codable {
        /// Who sent it.
        var sender: Data
        /// 1 for a request, 2 for an acceptance.
        var kind: UInt8
        var requestID: UUID
        var forgetDate: Date

        init(key: ContactStoreState.MessageKey, forgetDate: Date) {
            sender = key.person.rawRepresentation
            kind = key.kind.rawValue
            requestID = key.requestID
            self.forgetDate = forgetDate
        }

        /// The message, or nil if its sender or kind doesn't parse.
        var key: ContactStoreState.MessageKey? {
            guard let sender = try? Fingerprint(rawRepresentation: sender),
                  let kind = MessageContent.Kind(rawValue: kind) else { return nil }
            return ContactStoreState.MessageKey(person: sender, kind: kind, requestID: requestID)
        }
    }

    /// A request this store sent.
    struct StoredSentRequest: Codable {
        var recipient: Data
        var requestID: UUID
        var messageDate: Date
        var isAnswered: Bool

        init(key: ContactStoreState.MessageKey, request: ContactStoreState.SentRequest) {
            recipient = key.person.rawRepresentation
            requestID = key.requestID
            messageDate = request.messageDate
            isAnswered = request.isAnswered
        }
    }
}

extension Profile {
    /// A profile as the file holds it. App data longer than a profile holds, which only a damaged file has, is left
    /// out.
    init(stored name: String?, appData: Data?) {
        self.init(name: name, checkedAppData: appData.flatMap { $0.count <= Self.maximumAppDataLength ? $0 : nil })
    }
}
