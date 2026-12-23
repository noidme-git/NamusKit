import Foundation

/// Something a person attaches to a report to show what happened.
///
/// It's coded by its kind, with identifiers as bare text: `{"media":{"id":"…"}}`. A message's proof is opaque here:
/// the transport that carried the message makes it, and the operator checks it. Pure value code: it doesn't log.
public enum Evidence: Sendable, Hashable, Codable {
    /// A message, with the proof its transport made that it was sent as shown.
    case message(id: ReportSubject.ID, proof: Data)
    /// A photo or video already held by the operator's server, by its identifier, such as its content hash.
    case media(id: ReportSubject.ID)
    /// A link to where the problem is.
    case link(url: URL)
}
