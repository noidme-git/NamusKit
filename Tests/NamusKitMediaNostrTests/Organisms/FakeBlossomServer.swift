import Foundation
import NamusKitAPI
import NamusKitNostr
import NamusKitTesting
import Synchronization

/// A Blossom server inside the test process, over a `StubServer`: it keeps blobs by their SHA-256 and answers as
/// BUD-01, BUD-02, BUD-04 and BUD-06 say: whether it keeps a blob (`HEAD /<sha256>`), a preflight (`HEAD /upload`), an
/// upload (`PUT /upload`), a mirror (`PUT /mirror`) and a deletion (`DELETE /<sha256>`).
///
/// It keeps each blob for its owners, the keys that signed its uploads and mirrors, as a server that takes a blob down
/// only for its owners does: an upload or a mirror adds its signer, even to a blob the server keeps already; a deletion
/// removes only its signer, and the blob goes when no owner is left; a key that isn't an owner is refused (403), and a
/// request without an authorization it can read is unauthorized (401).
///
/// The answers a test queues come first, as a `StubServer`'s do, so a test can make it refuse or describe other bytes.
final class FakeBlossomServer: Sendable {
    /// A blob the server keeps: its size, when it's known, and the keys it keeps it for.
    private struct Blob {
        var size = 0
        var owners: Set<PublicKey> = []
    }

    /// The blobs a server keeps, by hash, and the changes uploads, mirrors and deletions make to their owners.
    private final class Blobs: Sendable {
        let kept: Mutex<[String: Blob]>

        init(_ kept: [String: Blob]) {
            self.kept = Mutex(kept)
        }

        /// Keeps the blob `hash` for `owner` too, with `size` when it's given, and says the size it knows.
        func keep(_ hash: String, for owner: PublicKey, size: Int? = nil) -> Int {
            kept.withLock { kept in
                var blob = kept[hash] ?? Blob()
                blob.size = size ?? blob.size
                blob.owners.insert(owner)
                kept[hash] = blob
                return blob.size
            }
        }

        /// Takes the blob `hash` down for `owner`, and gives the answer to the deletion.
        func delete(_ hash: String, for owner: PublicKey?) -> StubResponse {
            kept.withLock { kept in
                guard var blob = kept[hash] else { return .status(404) }
                guard let owner else { return .status(401) }
                guard blob.owners.remove(owner) != nil else { return .status(403) }
                kept[hash] = blob.owners.isEmpty ? nil : blob
                return .status(200)
            }
        }
    }

    let stub: StubServer
    private let blobs: Blobs

    /// A server that keeps no blob yet, and gives the queued `responses` first.
    convenience init(responses: [StubResponse] = []) {
        self.init(kept: [:], responses: responses)
    }

    /// A server that keeps the blobs `hashes` name already, for `owner`, and gives the queued `responses` first.
    convenience init(keeping hashes: Set<String>, for owner: PublicKey, responses: [StubResponse] = []) {
        self.init(
            kept: Dictionary(uniqueKeysWithValues: hashes.map { ($0, Blob(owners: [owner])) }),
            responses: responses
        )
    }

    private init(kept: [String: Blob], responses: [StubResponse]) {
        let blobs = Blobs(kept)
        self.blobs = blobs
        stub = StubServer(responses: responses) { request in Self.answer(request, keeping: blobs) }
    }

    /// The server's root URL.
    var baseURL: URL { stub.baseURL }

    /// The server's host name.
    var host: String { stub.host }

    /// The requests the server received, in order.
    var requests: [RecordedRequest] { stub.requests }

    /// The hashes of the blobs it keeps.
    var kept: Set<String> {
        blobs.kept.withLock { Set($0.keys) }
    }

    /// The keys the server keeps the blob `hash` for; empty when it doesn't keep it.
    func owners(of hash: String) -> Set<PublicKey> {
        blobs.kept.withLock { $0[hash]?.owners ?? [] }
    }

    /// The URL of the blob `hash` on this server.
    func url(of hash: String) -> URL {
        baseURL.appending(path: hash)
    }

    /// The authorization event `request` carries in its `Nostr <base64>` header; nil when it carries none, or one
    /// that isn't an authentic event.
    static func authorization(of request: RecordedRequest) -> Event? {
        guard let header = request.value(forHTTPHeaderField: "Authorization"), header.hasPrefix("Nostr "),
              let json = Data(base64Encoded: String(header.dropFirst("Nostr ".count))) else {
            return nil
        }
        return try? Event(parsing: json)
    }

    /// The answer a Blossom server gives `request`.
    private static func answer(_ request: RecordedRequest, keeping blobs: Blobs) -> StubResponse {
        let name = request.url.lastPathComponent
        let signer = authorization(of: request)?.author
        switch (request.method, request.url.path) {
        case (.head, "/upload"):
            return .status(200)
        case (.put, "/upload"):
            guard let signer else { return .status(401) }
            let hash = request.value(forHTTPHeaderField: "X-SHA-256") ?? ""
            return descriptor(hash: hash, size: blobs.keep(hash, for: signer, size: request.body.count))
        case (.put, "/mirror"):
            guard let signer else { return .status(401) }
            let source = try? JSONDecoder().decode([String: String].self, from: request.body)["url"]
            let hash = source.flatMap(URL.init(string:))?.lastPathComponent ?? ""
            return descriptor(hash: hash, size: blobs.keep(hash, for: signer))
        case (.head, _):
            return blobs.kept.withLock { $0[name] != nil } ? .status(200) : .status(404)
        case (.delete, _):
            return blobs.delete(name, for: signer)
        default:
            return .status(404)
        }
    }

    /// A blob's description, as a Blossom server answers an upload or a mirror with it.
    static func descriptor(hash: String, size: Int) -> StubResponse {
        .text(
            #"{"url":"https://cdn.example.com/\#(hash)","sha256":"\#(hash)","size":\#(size),"#
                + #""type":"image/jpeg","uploaded":1700000000}"#,
            headers: ["Content-Type": "application/json"]
        )
    }
}
