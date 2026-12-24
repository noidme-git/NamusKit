import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitTesting
import Testing

/// What a Blossom client logs under "nostr.blossom": each upload, fetch and deletion and what fails, with sizes and
/// statuses, never a server's host or a blob's hash.
extension LogCoverageTests {
    static let blob = Data("hello".utf8)
    static let blobHash = "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"

    func blossom(_ servers: [StubServer]) -> BlossomClient {
        BlossomClient(
            servers: servers.map(\.baseURL),
            route: servers[0].makeRoute(),
            timeout: nil,
            clock: ImmediateClock(),
            now: { .distantPast },
            log: log
        )
    }

    @Test func aBlossomClientLogsItsUploadsAndFetches() async throws {
        let open = StubServer { request in
            switch request.method {
            case .head: .status(405)
            case .put:
                .text(#"{"sha256":"\#(Self.blobHash)","size":5}"#, headers: ["Content-Type": "application/json"])
            default: .status(200, body: Self.blob)
            }
        }
        let closed = StubServer { _ in .status(403) }
        let client = blossom([open])
        let elsewhere = blossom([closed])
        let signer = FakeSigner(alice)

        _ = try await client.upload(Self.blob, contentType: "image/jpeg", to: open.baseURL, signedBy: signer)
        _ = try? await elsewhere.upload(Self.blob, contentType: "image/jpeg", to: closed.baseURL, signedBy: signer)
        _ = try? await client.upload(Self.blob, contentType: "image/jpeg", to: closed.baseURL, signedBy: signer)
        _ = try await client.blob(at: open.baseURL.appending(path: Self.blobHash))
        _ = try? await client.blob(at: closed.baseURL.appending(path: Self.blobHash))

        expectEntry(.debug, "nostr.blossom", "A server answered 405 to a preflight: sending the blob anyway")
        expectEntry(.info, "nostr.blossom", "Uploaded a blob of 5 bytes")
        expectEntry(
            .warning, "nostr.blossom", "A server refused to take a blob of 5 bytes: APIError.unacceptableStatus 403"
        )
        expectEntry(.warning, "nostr.blossom", "Didn't upload a blob: the server isn't one the client may reach")
        expectEntry(.debug, "nostr.blossom", "Fetched a blob of 5 bytes")
        expectEntry(
            .warning, "nostr.blossom", "Didn't fetch a blob: its URL isn't a blob's on a server the client may reach"
        )
        expectNoBlobShown(on: [open, closed])
    }

    @Test func aBlossomClientLogsItsDeletions() async throws {
        let gone = String(repeating: "a", count: 64)
        let refused = String(repeating: "b", count: 64)
        let server = StubServer { request in
            switch request.url.lastPathComponent {
            case gone: .status(404)
            case refused: .status(403)
            default: .status(200)
            }
        }
        let client = blossom([server])
        let signer = FakeSigner(alice)

        try await client.delete(server.baseURL.appending(path: Self.blobHash), signedBy: signer)
        try await client.delete(server.baseURL.appending(path: gone), signedBy: signer)
        _ = try? await client.delete(server.baseURL.appending(path: refused), signedBy: signer)
        _ = try? await client.delete(server.baseURL.appending(path: "photo.jpg"), signedBy: signer)

        expectEntry(.info, "nostr.blossom", "Deleted a blob")
        expectEntry(.debug, "nostr.blossom", "A blob to delete was gone already")
        expectEntry(.warning, "nostr.blossom", "Couldn't delete a blob: APIError.unacceptableStatus 403")
        expectEntry(
            .warning, "nostr.blossom", "Didn't delete a blob: its URL isn't a blob's on a server the client may reach"
        )
        expectNoBlobShown(on: [server], hashes: [gone, refused])
    }

    @Test func aBlossomClientLogsWhatItAsksForAndMirrors() async throws {
        let missing = String(repeating: "a", count: 64)
        let refused = String(repeating: "b", count: 64)
        let source = StubServer()
        let target = StubServer { request in
            switch (request.method, request.url.lastPathComponent) {
            case (.head, Self.blobHash): .status(200)
            case (.head, refused): .status(403)
            case (.put, "mirror") where request.body.range(of: Data(Self.blobHash.utf8)) != nil:
                .text(#"{"sha256":"\#(Self.blobHash)","size":5}"#, headers: ["Content-Type": "application/json"])
            case (.put, _): .status(403)
            default: .status(404)
            }
        }
        let client = blossom([target, source])
        let elsewhere = StubServer()
        let signer = FakeSigner(alice)

        _ = try await client.exists(target.baseURL.appending(path: Self.blobHash))
        _ = try await client.exists(target.baseURL.appending(path: missing))
        _ = try? await client.exists(target.baseURL.appending(path: refused))
        _ = try? await client.exists(elsewhere.baseURL.appending(path: Self.blobHash))
        let blob = source.baseURL.appending(path: Self.blobHash)
        _ = try await client.mirror(blob, to: target.baseURL, signedBy: signer)
        _ = try? await client.mirror(source.baseURL.appending(path: missing), to: target.baseURL, signedBy: signer)
        let offTheList = elsewhere.baseURL.appending(path: Self.blobHash)
        _ = try? await client.mirror(offTheList, to: target.baseURL, signedBy: signer)
        _ = try? await client.mirror(blob, to: elsewhere.baseURL, signedBy: signer)

        expectEntry(.debug, "nostr.blossom", "A server keeps a blob asked for")
        expectEntry(.debug, "nostr.blossom", "A server doesn't keep a blob asked for")
        expectEntry(.warning, "nostr.blossom", "Couldn't ask a server for a blob: APIError.unacceptableStatus 403")
        expectEntry(
            .warning, "nostr.blossom", "Didn't ask for a blob: its URL isn't a blob's on a server the client may reach"
        )
        expectEntry(.info, "nostr.blossom", "Mirrored a blob to another server")
        expectEntry(.warning, "nostr.blossom", "A server didn't mirror a blob: APIError.unacceptableStatus 403")
        expectEntry(
            .warning, "nostr.blossom", "Didn't mirror a blob: its URL isn't a blob's on a server the client may reach"
        )
        expectEntry(.warning, "nostr.blossom", "Didn't mirror a blob: the server isn't one the client may reach")
        expectNoBlobShown(on: [source, target, elsewhere], hashes: [missing, refused])
    }

    /// Expects every entry to be under "nostr.blossom" or its requests' "api" and "api.signing", and none to show a
    /// server's host, a blob's hash or a key.
    func expectNoBlobShown(
        on servers: [StubServer],
        hashes: [String] = [],
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let hidden = servers.map(\.host) + [Self.blobHash, alice.publicKey.hexEncodedString()] + hashes
        for entry in sink.entries {
            let category = entry.category
            let expected: Set = ["nostr.blossom", "api", "api.signing"]
            #expect(expected.contains(category), "\(category)", sourceLocation: sourceLocation)
            for text in hidden {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}
