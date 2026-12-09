import Foundation
import NamusKitCalls

/// The form a history takes in its file: JSON with a version, and every call's record.
///
/// ```json
/// {"version":1,"records":[{"id":"…","handle":"…","handleKind":"generic","direction":"incoming","hasVideo":false,
///  "startDate":1767225600,"endedDate":1767225660,"endReason":"unanswered"}]}
/// ```
///
/// Dates are seconds since 1970. A file of another version, or one that doesn't read as a history, is refused rather
/// than read in part, so nothing in it is lost by writing over it.
enum CallHistoryArchive {
    /// The version this kit writes and reads.
    static let version = 1

    /// The file's contents for `records`.
    static func encode(_ records: [CallRecord]) throws -> Data {
        let file = File(version: version, records: records.map(Entry.init))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(file)
    }

    /// The records in a file's contents.
    ///
    /// - Throws: ``CallHistoryError/unsupportedVersion`` for a file of another version, and
    ///   ``CallHistoryError/malformedFile`` for one that isn't a history.
    static func decode(_ data: Data) throws(CallHistoryError) -> [CallRecord] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let header = try? decoder.decode(Header.self, from: data) else { throw .malformedFile }
        guard header.version == version else { throw .unsupportedVersion }
        guard let file = try? decoder.decode(File.self, from: data) else { throw .malformedFile }
        var records: [CallRecord] = []
        records.reserveCapacity(file.records.count)
        for entry in file.records {
            guard let record = entry.record else { throw .malformedFile }
            records.append(record)
        }
        return records
    }

    /// The part of a file every version keeps.
    private struct Header: Decodable {
        var version: Int
    }

    private struct File: Codable {
        var version: Int
        var records: [Entry]
    }

    /// One record, in the file's words.
    private struct Entry: Codable {
        var id: UUID
        var handle: String
        var handleKind: String
        var displayName: String?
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
            displayName = record.displayName
            direction = record.direction == .incoming ? "incoming" : "outgoing"
            hasVideo = record.hasVideo
            startDate = record.startDate
            connectedDate = record.connectedDate
            endedDate = record.endedDate
            endReason = Self.name(of: record.endReason)
        }

        /// The record, or nil when a word in the entry isn't one the kit writes.
        var record: CallRecord? {
            guard let kind = Self.kind(named: handleKind),
                  let reason = CallEndReason.allCases.first(where: { Self.name(of: $0) == endReason }) else { return nil }
            let direction: Call.Direction
            switch self.direction {
            case "incoming": direction = .incoming
            case "outgoing": direction = .outgoing
            default: return nil
            }
            return CallRecord(
                id: id,
                handle: CallHandle(handle, kind: kind),
                displayName: displayName,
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

        /// A reason's word in the file: its case's name, kept here so the file's words never change with the logs'.
        private static func name(of reason: CallEndReason) -> String {
            switch reason {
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
