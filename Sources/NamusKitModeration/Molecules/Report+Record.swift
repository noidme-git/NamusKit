import CryptoKit
import Foundation
import NamusKitWire

extension Report {
    /// The digest of the report as filed: SHA-256 over its canonical record, in lowercase hex.
    ///
    /// The operator works out the same digest over the report as it recorded it and sends it back on the ticket's
    /// updates, so ``ReportTicket/recordMatches(_:)`` can show the person the operator holds what they filed. The
    /// record is this object, written as canonical JSON (RFC 8785):
    ///
    /// ```json
    /// {"answers":{"contact":"…","isOnBehalf":true,"links":["https://…"]},"creationDate":1800000000,
    ///  "details":"…","evidenceCount":2,"id":"…","reasonID":"…",
    ///  "subject":{"context":"…","kind":"message","owner":"…","subjectID":"…"},"v":1}
    /// ```
    ///
    /// - `v` is the record's format, 1.
    /// - `creationDate` is in whole seconds since 1970, rounded down, kept between 0 and 2⁵³ − 1.
    /// - `contact`, `isOnBehalf`, `context` and `owner` are left out when the report has none; `details` is there even
    ///   when it's empty, and `links` even when there are none.
    /// - Of the evidence, only how many pieces there are: its bytes stay out, so a proof the operator keeps apart
    ///   doesn't change the digest.
    ///
    /// Text is its UTF-8 as the person typed it, never normalised. The digest stands for the person's own words, so
    /// it's personal data: code that logs never writes it. Pure value code: it doesn't log.
    public var recordDigest: String {
        Hex.encode(SHA256.hash(data: record))
    }

    /// The report's canonical record, the bytes ``recordDigest`` is worked out over.
    var record: Data {
        var subject: [String: JSONValue] = [
            "kind": .string(self.subject.kind.rawValue),
            "subjectID": .string(self.subject.subjectID.rawValue)
        ]
        subject["owner"] = self.subject.owner.map { .string($0.rawValue) }
        subject["context"] = self.subject.context.map { .string($0.rawValue) }
        var answers: [String: JSONValue] = ["links": .array(self.answers.links.map { .string($0.absoluteString) })]
        answers["isOnBehalf"] = self.answers.isOnBehalf.map(JSONValue.bool)
        answers["contact"] = self.answers.contact.map(JSONValue.string)
        return JSONValue.canonical(.object([
            "v": 1,
            "id": .string(id.rawValue),
            "subject": .object(subject),
            "reasonID": .string(reasonID.rawValue),
            "details": .string(details),
            "answers": .object(answers),
            "creationDate": .number(Double(creationDate.wholeSeconds)),
            "evidenceCount": .number(Double(evidence.count))
        ]))
    }
}

extension ReportTicket {
    /// Whether the operator recorded the report as it was filed: true when `update`'s ``Update/recordDigest`` is the
    /// ticket's own ``recordDigest``, false when it's another; nil when there's nothing to match, as the update is
    /// another ticket's or gives no digest, or the ticket keeps none. Pure value code: it doesn't log.
    ///
    /// - Parameter update: What the operator says about a ticket.
    public func recordMatches(_ update: Update) -> Bool? {
        guard update.number == number, let theirs = update.recordDigest, let ours = recordDigest else { return nil }
        return theirs == ours
    }
}

extension Date {
    /// The date in whole seconds since 1970, rounded down, and kept between 1970 and the latest second a JSON number
    /// carries exactly, 2⁵³ − 1; a date that isn't finite gives one of the two ends.
    var wholeSeconds: Int {
        let seconds = timeIntervalSince1970.rounded(.down)
        guard seconds > 0 else { return 0 }
        guard seconds < Double(JSONValue.largestExactInteger) else { return JSONValue.largestExactInteger }
        return Int(seconds)
    }
}

extension JSONValue {
    /// The largest whole number a JSON number carries exactly, 2⁵³ − 1: the bound of every number the kit writes.
    static let largestExactInteger = (1 << 53) - 1

    /// `value` as canonical JSON. Only values this kit builds come here, whose numbers are whole and within ±2⁵³, so
    /// encoding can't fail.
    static func canonical(_ value: JSONValue) -> Data {
        do {
            return try CanonicalJSONEncoder().encode(value)
        } catch {
            preconditionFailure("A record the kit builds holds only whole numbers within ±2⁵³")
        }
    }
}
