import Foundation
import NamusKitCore
import NamusKitModeration
import NamusKitWire

/// How an operator feed keeps its deny list and the date it has read removals up to, in its file: a format version as
/// a LEB128 varint, by NamusKitWire's `EnvelopeFormat`, then a JSON document.
///
/// ```json
/// {"people":["npub1…"],"since":1799999940,"subjects":["30402:…:bicycle"],"updated":1799999940}
/// ```
///
/// Dates are whole seconds since 1970, and `since` and `updated` are left out when there's none. The lists are sorted,
/// so the same list always gives the same bytes. Readers ignore keys they don't know, so a later version can add fields
/// older ones skip; a change older readers must not miss takes a new version, which they refuse rather than
/// overwrite. An identifier this version refuses is left out and counted, so one entry can't make the list unreadable.
/// Pure value code: it doesn't log.
enum OperatorFeedArchive {
    /// The versions of the stored format.
    enum Version: UInt8, Sendable {
        /// The first.
        case first = 1
    }

    /// Why a file couldn't be read.
    enum Failure: Error, Sendable, Hashable {
        /// A newer version of the kit wrote it.
        case unsupportedVersion
        /// It isn't an operator feed's file.
        case malformed
    }

    /// What a file holds.
    struct Contents: Sendable, Hashable {
        /// The deny list.
        var denyList = DenyList()
        /// The date the feed has read the operator's removals up to; nil when it has read none.
        var since: Date?
        /// How many identifiers the file held that this version refuses, and left out.
        var skippedCount = 0
    }

    /// The envelope that labels the JSON with its version.
    private static let envelope = EnvelopeFormat<Version>()

    /// The file's bytes for `contents`.
    static func encode(_ contents: Contents) throws -> Data {
        let document = Document(
            people: contents.denyList.people.map(\.rawValue).sorted(),
            since: contents.since.map(wholeSeconds),
            subjects: contents.denyList.subjects.map(\.rawValue).sorted(),
            updated: contents.denyList.updatedDate.map(wholeSeconds)
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try envelope.encode(try encoder.encode(document), version: .first)
    }

    /// What a file's bytes hold.
    ///
    /// - Throws: ``Failure/unsupportedVersion`` when a newer version of the kit wrote it, and ``Failure/malformed``
    ///   when it isn't an operator feed's file.
    static func decode(_ data: some DataProtocol) throws(Failure) -> Contents {
        let versioned: VersionedEnvelope<Version>
        do {
            versioned = try envelope.decode(data)
        } catch {
            throw .malformed
        }
        guard case .known(.first, let json) = versioned else { throw .unsupportedVersion }
        let document: Document
        do {
            document = try JSONDecoder().decode(Document.self, from: Data(json))
        } catch {
            throw .malformed
        }
        let subjects = document.subjects.compactMap(ContentID.init(rawValue:))
        let people = document.people.compactMap(PersonID.init(rawValue:))
        let skipped = document.subjects.count - subjects.count + document.people.count - people.count
        return Contents(
            denyList: DenyList(
                subjects: Set(subjects),
                people: Set(people),
                updatedDate: document.updated.map { Date(timeIntervalSince1970: TimeInterval($0)) }
            ),
            since: document.since.map { Date(timeIntervalSince1970: TimeInterval($0)) },
            skippedCount: skipped
        )
    }

    /// `date` in whole seconds since 1970, rounded down.
    private static func wholeSeconds(_ date: Date) -> Int64 {
        Int64(date.timeIntervalSince1970.rounded(.down))
    }

    /// The JSON document, as this version writes and reads it.
    private struct Document: Codable {
        var people: [String]
        var since: Int64?
        var subjects: [String]
        var updated: Int64?
    }
}
