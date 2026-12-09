import Foundation
import NamusKitCalls
import NamusKitContacts
import NamusKitWire

/// How a ``CallHistoryModel`` keeps its history in its file: a format version as a LEB128 varint, by NamusKitWire's
/// `EnvelopeFormat`, then a JSON document of every call's record.
///
/// ```json
/// {"records":[{"direction":"incoming","endReason":"unanswered","endedDate":1767225660,"handle":"…",
///  "handleKind":"generic","hasVideo":false,"id":"…","startDate":1767225600}]}
/// ```
///
/// Dates are seconds since 1970. Readers ignore JSON keys they don't know, so a later version can add fields older
/// ones skip; a change older readers must not miss takes a new version, which they refuse rather than overwrite. A
/// record that doesn't parse, or holds a word this version doesn't know, such as an end reason a newer NamusKitCalls
/// added, is left out and counted, so one record can't make the whole history unreadable; the next save writes the
/// file without it.
enum CallHistoryArchive {
    /// The versions of the stored format.
    enum Version: UInt8, Sendable {
        /// The first.
        case first = 1
    }

    /// The envelope that labels the JSON with its version.
    static let envelope = EnvelopeFormat<Version>()

    /// What a file holds, as this version reads it.
    struct Contents: Sendable, Equatable {
        /// The records it could read, in the file's order.
        var records: [CallRecord]
        /// How many records it left out, as they didn't parse or held words this version doesn't know.
        var skippedCount = 0
    }

    /// The file's bytes for `records`.
    static func encode(_ records: [CallRecord]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        let json = try encoder.encode(Document(records: records.map(Entry.init)))
        return try envelope.encode(json, version: .first)
    }

    /// What a file's bytes hold.
    ///
    /// - Throws: ``CallHistoryError/unsupportedVersion`` if a newer version of the kit wrote it, and
    ///   ``CallHistoryError/malformedStoredData`` if it isn't a history at all.
    static func decode(_ data: Data) throws(CallHistoryError) -> Contents {
        let contents: VersionedEnvelope<Version>
        do {
            contents = try envelope.decode(data)
        } catch {
            throw .malformedStoredData
        }
        guard case .known(.first, let json) = contents else { throw .unsupportedVersion }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let document: StoredDocument
        do {
            document = try decoder.decode(StoredDocument.self, from: json)
        } catch {
            throw .malformedStoredData
        }
        let records = document.records.compactMap { $0.entry?.record }
        return Contents(records: records, skippedCount: document.records.count - records.count)
    }

    /// The JSON document, as this version writes it.
    private struct Document: Encodable {
        var records: [Entry]
    }

    /// The JSON document, as this version reads it: each record on its own, so one that doesn't parse is left out.
    private struct StoredDocument: Decodable {
        var records: [StoredEntry]
    }

    /// One record as read: the entry, or nil when it doesn't parse.
    private struct StoredEntry: Decodable {
        var entry: Entry?

        init(from decoder: any Decoder) throws {
            entry = try? Entry(from: decoder)
        }
    }

    /// One record, in the file's words.
    private struct Entry: Codable {
        var id: UUID
        var handle: String
        var handleKind: String
        var claimedName: String?
        var direction: String
        var hasVideo: Bool
        var startDate: Date
        var connectedDate: Date?
        var endedDate: Date
        var endReason: String

        init(_ record: CallRecord) {
            id = record.id
            handle = record.handle.value
            handleKind = Self.name(of: record.handle.kind)
            claimedName = record.claimedName
            direction = record.direction == .incoming ? "incoming" : "outgoing"
            hasVideo = record.hasVideo
            startDate = record.startDate
            connectedDate = record.connectedDate
            endedDate = record.endedDate
            endReason = record.endReason.archiveName
        }

        /// The record, or nil when a word in the entry isn't one this version writes. A claimed name is cleaned again,
        /// as the file may come from anywhere.
        var record: CallRecord? {
            guard let kind = Self.kind(named: handleKind),
                  let reason = CallEndReason.allCases.first(where: { $0.archiveName == endReason }) else {
                return nil
            }
            let direction: Call.Direction
            switch self.direction {
            case "incoming": direction = .incoming
            case "outgoing": direction = .outgoing
            default: return nil
            }
            return CallRecord(
                id: id,
                handle: CallHandle(handle, kind: kind),
                claimedName: Profile(name: claimedName).name,
                direction: direction,
                hasVideo: hasVideo,
                startDate: startDate,
                connectedDate: connectedDate,
                endedDate: endedDate,
                endReason: reason
            )
        }

        private static func name(of kind: CallHandle.Kind) -> String {
            switch kind {
            case .generic: "generic"
            case .phoneNumber: "phoneNumber"
            case .emailAddress: "emailAddress"
            }
        }

        private static func kind(named name: String) -> CallHandle.Kind? {
            switch name {
            case "generic": .generic
            case "phoneNumber": .phoneNumber
            case "emailAddress": .emailAddress
            default: nil
            }
        }
    }
}

extension CallEndReason {
    /// The reason's word in a history's file: its case's name, kept apart from the logs' names so the file's words
    /// never change with them.
    fileprivate var archiveName: String {
        switch self {
        case .hungUp: "hungUp"
        case .declined: "declined"
        case .remoteHungUp: "remoteHungUp"
        case .remoteDeclined: "remoteDeclined"
        case .remoteBusy: "remoteBusy"
        case .busy: "busy"
        case .unanswered: "unanswered"
        case .silenced: "silenced"
        case .couldNotConnect: "couldNotConnect"
        case .connectionLost: "connectionLost"
        case .failed: "failed"
        case .answeredElsewhere: "answeredElsewhere"
        case .declinedElsewhere: "declinedElsewhere"
        }
    }
}
