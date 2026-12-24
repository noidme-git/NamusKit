import Foundation
import NamusKitAPI
import NamusKitTesting
import Synchronization

/// A Blossom server inside the test process, over a `StubServer`: it keeps blobs by their SHA-256 and answers as
/// BUD-01, BUD-02, BUD-04 and BUD-06 say: whether it keeps a blob (`HEAD /<sha256>`), a preflight (`HEAD /upload`), an
/// upload (`PUT /upload`), a mirror (`PUT /mirror`) and a deletion (`DELETE /<sha256>`).
///
/// The answers a test queues come first, as a `StubServer`'s do, so a test can make it refuse or describe other bytes.
final class FakeBlossomServer: Sendable {
    /// The blobs a server keeps, by hash, with each one's size when it's known.
    private final class Blobs: Sendable {
        let sizes: Mutex<[String: Int]>

        init(_ hashes: Set<String>) {
            sizes = Mutex(Dictionary(uniqueKeysWithValues: hashes.map { ($0, 0) }))
        }
    }

    let stub: StubServer
    private let blobs: Blobs

    /// A server that keeps the blobs `hashes` name already, and gives the queued `responses` first.
    init(keeping hashes: Set<String> = [], responses: [StubResponse] = []) {
        let blobs = Blobs(hashes)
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
        blobs.sizes.withLock { Set($0.keys) }
    }

    /// The URL of the blob `hash` on this server.
    func url(of hash: String) -> URL {
        baseURL.appending(path: hash)
    }

    /// The answer a Blossom server gives `request`.
    private static func answer(_ request: RecordedRequest, keeping blobs: Blobs) -> StubResponse {
        let name = request.url.lastPathComponent
        switch (request.method, request.url.path) {
        case (.head, "/upload"):
            return .status(200)
        case (.put, "/upload"):
            let hash = request.value(forHTTPHeaderField: "X-SHA-256") ?? ""
            blobs.sizes.withLock { $0[hash] = request.body.count }
            return descriptor(hash: hash, size: request.body.count)
        case (.put, "/mirror"):
            let source = try? JSONDecoder().decode([String: String].self, from: request.body)["url"]
            let hash = source.flatMap(URL.init(string:))?.lastPathComponent ?? ""
            let size = blobs.sizes.withLock { sizes in
                sizes[hash] = sizes[hash] ?? 0
                return sizes[hash] ?? 0
            }
            return descriptor(hash: hash, size: size)
        case (.head, _):
            return blobs.sizes.withLock { $0[name] != nil } ? .status(200) : .status(404)
        case (.delete, _):
            return blobs.sizes.withLock { $0.removeValue(forKey: name) != nil } ? .status(200) : .status(404)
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
