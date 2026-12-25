import CryptoKit
import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitWire

/// A client for Blossom servers, which keep blobs, such as photos, under the SHA-256 of their bytes (BUD-01, BUD-02,
/// BUD-04, BUD-06): it asks whether a server keeps a blob, uploads one once the server says it would take it, asks
/// another server to copy one, fetches one and checks its bytes against its address, and deletes one.
///
/// Each upload, copy and deletion carries an authorization of kind 24242 that the ``NostrSigner`` signs for that one
/// blob, on that one server, for a short while: a fresh one for every attempt, so a retry after a long wait isn't
/// refused for an old one, and a copy of one is good for nothing else. Which signer signs is the caller's choice for
/// each call, such as the person's own for what they publish, or a ``LocalSigner`` for a key made for one upload alone.
///
/// The client reaches only the `https` servers it's given, as an allowlist, and names none of its own: a blob's URL on
/// any other host, or one that doesn't name a blob by its hash, is never requested, nor handed to a server to copy.
/// Requests go through NamusKitAPI's `APIClient`, on the network route and with the retries the app gives, and fail
/// with its `APIError`:
///
/// - `APIError.invalidURL` for a URL that isn't a blob's on one of the servers, or a server that isn't one of them,
///   before anything is sent;
/// - `APIError.signingFailed(_:)` with the ``SignerError`` when the signer doesn't sign, such as
///   ``SignerError/refused``, or signs another event than the one it was asked to, ``SignerError/invalidAnswer``;
/// - `APIError.cancelled` when the task is cancelled, even while the signer waits;
/// - `APIError.decodingFailed(_:)` for fetched bytes that don't hash to their address, or an upload's or a copy's
///   answer that describes other bytes;
/// - the server's refusal or the connection's failure as each attempt's `APIError` says.
///
/// ```swift
/// let blossom = BlossomClient(servers: [URL(string: "https://media.example.com/")!, spareServer])
/// let url = try await blossom.upload(photo, contentType: "image/jpeg", to: blossom.servers[0], signedBy: signer)
/// _ = try await blossom.mirror(url, to: spareServer, signedBy: signer)
/// let bytes = try await blossom.blob(at: url)
/// try await blossom.delete(url, signedBy: signer)
/// ```
public struct BlossomClient: Sendable {
    /// The servers the client may reach, in the order given: each an `https` URL that blobs' addresses go under.
    public let servers: [URL]

    private let authorizationLifetime: Duration
    private let maximumBlobBytes: Int
    /// Makes a client for a server's API, with the middleware given, on the route, retries, clock and log the client
    /// was given.
    private let makeAPIClient: @Sendable (_ server: URL, _ middleware: [any Middleware]) -> APIClient
    private let now: @Sendable () -> Date
    private let log: Log

    /// Creates a client for `servers`.
    ///
    /// - Parameters:
    ///   - servers: The servers the client may reach: each an `https` URL, usually a host's root, such as
    ///     `https://media.example.com/`. Others are left out.
    ///   - route: The network route requests take; a direct route of the client's own by default.
    ///   - retryPolicy: How failed requests are retried.
    ///   - timeout: How long one attempt may take, as for an `APIClient`: 60 seconds by default; nil leaves only the
    ///     session's own timeouts.
    ///   - authorizationLifetime: How long each authorization is good for after it's signed: 10 minutes by default,
    ///     enough for a server whose clock is a few minutes ahead of the device's.
    ///   - maximumBlobBytes: The most bytes a fetched blob may hold: 16 MiB by default.
    ///   - clock: The clock that times retries and timeouts.
    ///   - now: Today's date, which dates each authorization.
    ///   - log: Where the client logs, under "nostr.blossom", what it uploads, fetches and deletes and what fails:
    ///     sizes and statuses, never a server's host, a blob's hash or a key. Its requests log under "api".
    public init(
        servers: [URL],
        route: some NetworkRoute = DirectRoute(),
        retryPolicy: RetryPolicy = .standard,
        timeout: Duration? = .seconds(60),
        authorizationLifetime: Duration = .seconds(600),
        maximumBlobBytes: Int = 16 * 1_048_576,
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.servers = servers.filter { $0.scheme == "https" && $0.host() != nil }
        self.authorizationLifetime = authorizationLifetime
        self.maximumBlobBytes = maximumBlobBytes
        self.now = now
        makeAPIClient = { server, middleware in
            APIClient(
                baseURL: server,
                route: route,
                middleware: middleware,
                retryPolicy: retryPolicy,
                timeout: timeout,
                clock: clock,
                log: log
            )
        }
        var log = log
        log.category = "nostr.blossom"
        self.log = log
    }

    /// Uploads `data` to `server`, once the server says it would take it, and gives back the blob's URL there.
    ///
    /// It first asks the server whether it would take a blob of this hash, size and type (BUD-06), so bytes it would
    /// refuse are never sent; a server that doesn't answer such questions (404, 405 or 501) is sent the bytes anyway.
    /// The server's answer must describe these bytes: their hash and their size.
    ///
    /// - Parameters:
    ///   - data: The blob's bytes, such as a photo prepared for upload.
    ///   - contentType: The bytes' media type, such as "image/jpeg".
    ///   - server: One of ``servers``.
    ///   - signer: Signs the authorizations; the server keeps the blob as theirs.
    /// - Returns: The blob's URL on `server`: the server's URL and the bytes' SHA-256 in hex.
    /// - Throws: An `APIError`, as the type's documentation lists.
    public func upload(
        _ data: Data,
        contentType: String,
        to server: URL,
        signedBy signer: some NostrSigner
    ) async throws(APIError) -> URL {
        guard let server = servers.first(where: { $0 == server }) else {
            log.warning("Didn't upload a blob: the server isn't one the client may reach")
            throw .invalidURL
        }
        let hash = Self.hash(of: data)
        let client = client(for: server, authorizing: .upload, of: hash, signedBy: signer)
        do throws(APIError) {
            try await client.send(.preflight(hash: hash, size: data.count, contentType: contentType))
        } catch {
            guard let status = error.statusCode, Self.statusesWithoutPreflight.contains(status) else {
                log.warning("A server refused to take a blob of \(data.count) bytes: \(error)")
                throw error
            }
            log.debug("A server answered \(status) to a preflight: sending the blob anyway")
        }
        try await client.send(.upload(data, hash: hash, contentType: contentType))
        log.info("Uploaded a blob of \(data.count) bytes")
        return server.appending(path: hash)
    }

    /// The bytes of the blob at `url`, checked against the hash its URL names.
    ///
    /// - Parameter url: The blob's URL on one of ``servers``: the server's URL, then the blob's SHA-256 in lowercase
    ///   hex, perhaps with an extension, such as `…/2cf2…9824.jpg`.
    /// - Returns: The blob's bytes, which hash to its address.
    /// - Throws: An `APIError`, as the type's documentation lists.
    public func blob(at url: URL) async throws(APIError) -> Data {
        guard let address = blobAddress(url) else {
            log.warning("Didn't fetch a blob: its URL isn't a blob's on a server the client may reach")
            throw .invalidURL
        }
        var endpoint = Endpoint<Data>(path: "\(address.name)") { data, _ in
            guard Self.hash(of: data) == address.hash else { throw BlobMismatch() }
            return data
        }
        endpoint.maximumResponseBytes = maximumBlobBytes
        let data = try await makeAPIClient(address.server, []).send(endpoint)
        log.debug("Fetched a blob of \(data.count) bytes")
        return data
    }

    /// Whether the server keeps the blob at `url`, asked without fetching its bytes (`HEAD /<sha256>`, BUD-01).
    ///
    /// A blob the server keeps may be another key's: a server may keep one blob for several keys and delete it only
    /// for the keys that uploaded or copied it. So a caller that must be able to delete a blob uploads or mirrors it
    /// even when the server keeps it, and the server then keeps it for that signer too.
    ///
    /// - Parameter url: The blob's URL on one of ``servers``, perhaps with an extension.
    /// - Returns: True when the server keeps the blob; false when it answers 404 (Not Found).
    /// - Throws: An `APIError`, as the type's documentation lists.
    public func exists(_ url: URL) async throws(APIError) -> Bool {
        guard let address = blobAddress(url) else {
            log.warning("Didn't ask for a blob: its URL isn't a blob's on a server the client may reach")
            throw .invalidURL
        }
        do throws(APIError) {
            try await makeAPIClient(address.server, []).send(Endpoint<Void>(method: .head, path: "\(address.hash)"))
            log.debug("A server keeps a blob asked for")
            return true
        } catch let error where error.statusCode == 404 {
            log.debug("A server doesn't keep a blob asked for")
            return false
        } catch {
            log.warning("Couldn't ask a server for a blob: \(error)")
            throw error
        }
    }

    /// Asks `server` to keep a copy of the blob at `url`, which it fetches from there itself (BUD-04), so the bytes
    /// aren't sent from the device again, and gives back the copy's URL. The answer must describe the blob's hash.
    ///
    /// - Parameters:
    ///   - url: The blob's URL on another of ``servers``, as ``upload(_:contentType:to:signedBy:)`` gave it.
    ///   - server: One of ``servers``, to keep the copy.
    ///   - signer: Signs the authorization, as for an upload: the server keeps the copy as theirs.
    /// - Returns: The copy's URL on `server`: the server's URL and the blob's SHA-256 in hex.
    /// - Throws: An `APIError`, as the type's documentation lists.
    public func mirror(_ url: URL, to server: URL, signedBy signer: some NostrSigner) async throws(APIError) -> URL {
        guard let address = blobAddress(url) else {
            log.warning("Didn't mirror a blob: its URL isn't a blob's on a server the client may reach")
            throw .invalidURL
        }
        guard let server = servers.first(where: { $0 == server }) else {
            log.warning("Didn't mirror a blob: the server isn't one the client may reach")
            throw .invalidURL
        }
        do throws(APIError) {
            try await client(for: server, authorizing: .upload, of: address.hash, signedBy: signer)
                .send(.mirror(url, hash: address.hash))
        } catch {
            log.warning("A server didn't mirror a blob: \(error)")
            throw error
        }
        log.info("Mirrored a blob to another server")
        return server.appending(path: address.hash)
    }

    /// The URL that names the blob at `url` as ``upload(_:contentType:to:signedBy:)`` gives it: its server and its
    /// hash, without an extension. Two URLs name one blob when their canonical URLs are equal.
    ///
    /// - Returns: Nil when `url` isn't a blob's address on one of ``servers``.
    public func canonicalURL(of url: URL) -> URL? {
        blobAddress(url).map { $0.server.appending(path: $0.hash) }
    }

    /// Deletes the blob at `url` from its server. A blob the server no longer has (404) counts as deleted.
    ///
    /// - Parameters:
    ///   - url: The blob's URL on one of ``servers``, as ``upload(_:contentType:to:signedBy:)`` gave it.
    ///   - signer: Signs the authorization: a key that uploaded or copied the blob.
    /// - Throws: An `APIError`, as the type's documentation lists.
    public func delete(_ url: URL, signedBy signer: some NostrSigner) async throws(APIError) {
        guard let address = blobAddress(url) else {
            log.warning("Didn't delete a blob: its URL isn't a blob's on a server the client may reach")
            throw .invalidURL
        }
        do throws(APIError) {
            try await client(for: address.server, authorizing: .delete, of: address.hash, signedBy: signer)
                .send(Endpoint<Void>(method: .delete, path: "\(address.hash)"))
            log.info("Deleted a blob")
        } catch let error where error.statusCode == 404 {
            log.debug("A blob to delete was gone already")
        } catch {
            log.warning("Couldn't delete a blob: \(error)")
            throw error
        }
    }
}

extension BlossomClient {
    /// What an authorization lets a server do with one blob: the value of its `t` tag.
    enum Action: String {
        case upload
        case delete

        /// What the authorization says it's for, as its content: for people to read.
        var summary: String {
            switch self {
            case .upload: "Upload a blob"
            case .delete: "Delete a blob"
            }
        }
    }

    /// The statuses a server that doesn't answer preflights gives one: the upload goes ahead.
    static let statusesWithoutPreflight: Set<Int> = [404, 405, 501]

    /// The SHA-256 of `data`, in lowercase hex: a blob's address.
    static func hash(of data: Data) -> String {
        Hex.encode(Data(SHA256.hash(data: data)))
    }

    /// Where a blob is: the server, its name there, and its hash.
    struct BlobAddress {
        /// The server, one of the client's.
        let server: URL
        /// The URL's last path component: the hash, perhaps with an extension.
        let name: String
        /// The SHA-256 of the blob's bytes, in lowercase hex.
        let hash: String
    }

    /// Where the blob at `url` is; nil when `url` isn't a blob's address on one of the servers: on a server's host and
    /// directly under its path, named by 64 lowercase hex digits and perhaps an extension.
    func blobAddress(_ url: URL) -> BlobAddress? {
        let name = url.lastPathComponent
        let hash = String(name.prefix { $0 != "." })
        guard LowercaseHex.decode(hash, byteCount: SHA256.byteCount) != nil,
              url.scheme == "https", url.query() == nil, url.fragment() == nil,
              let server = servers.first(where: { Self.holds($0, url) }) else {
            return nil
        }
        return BlobAddress(server: server, name: name, hash: hash)
    }

    /// Whether `url` sits directly under `server`'s path, on its host and port.
    private static func holds(_ server: URL, _ url: URL) -> Bool {
        let directory = url.deletingLastPathComponent()
        return directory.host()?.lowercased() == server.host()?.lowercased()
            && directory.port == server.port
            && directory.path() == (server.path().hasSuffix("/") ? server.path() : server.path() + "/")
    }

    /// A client for `server`'s API whose every attempt carries a fresh authorization to `action` the blob `hash`.
    func client(
        for server: URL,
        authorizing action: Action,
        of hash: String,
        signedBy signer: some NostrSigner
    ) -> APIClient {
        let authorizing = SigningMiddleware(
            sign: { [self] _ in
                do throws(SignerError) {
                    return ["Authorization": try await authorization(action, of: hash, on: server, signedBy: signer)]
                } catch .cancelled {
                    // The middleware ends a cancelled signing as it ends a cancelled request.
                    throw CancellationError()
                }
            },
            log: log
        )
        return makeAPIClient(server, [authorizing])
    }

    /// The `Authorization` header's value for `action` on the blob `hash` at `server`, as `HTTPAuthorization` writes
    /// each `Nostr` credential: the signed event, dated now and expiring after the authorization's lifetime (BUD-01),
    /// and naming the server's host, so no other server takes it.
    func authorization(
        _ action: Action,
        of hash: String,
        on server: URL,
        signedBy signer: some NostrSigner
    ) async throws(SignerError) -> String {
        let date = now()
        let event = UnsignedEvent(
            author: signer.publicKey,
            kind: .blobAuthorization,
            tags: [
                Event.Tag("t", [action.rawValue]),
                Event.Tag("x", [hash]),
                .expiration(date.addingTimeInterval(authorizationLifetime.timeInterval)),
                Event.Tag("server", [server.host()?.lowercased() ?? ""])
            ],
            content: action.summary,
            createdAt: date
        )
        let signed = try await event.signed(by: signer)
        return HTTPAuthorization.headerValue(carrying: signed)
    }

    /// A blob's bytes, or a server's description of them, don't match the hash or size they should have.
    struct BlobMismatch: Error {}
}

extension Endpoint where Response == Void {
    /// Asks a Blossom server whether it would take a blob of this hash, size and type (BUD-06).
    fileprivate static func preflight(hash: String, size: Int, contentType: String) -> Endpoint {
        Endpoint(
            method: .head,
            path: "upload",
            headers: ["X-SHA-256": hash, "X-Content-Length": String(size), "X-Content-Type": contentType]
        )
    }

    /// Uploads a blob to a Blossom server (BUD-02), whose answer must describe these bytes: their hash and size.
    fileprivate static func upload(_ data: Data, hash: String, contentType: String) -> Endpoint {
        Endpoint(
            method: .put,
            path: "upload",
            headers: ["X-SHA-256": hash],
            body: .data(data, contentType: contentType)
        ) { body, _ in
            let descriptor = try JSONDecoder().decode(BlobDescriptor.self, from: body)
            guard descriptor.sha256 == hash, descriptor.size == data.count else {
                throw BlossomClient.BlobMismatch()
            }
        }
    }

    /// Asks a Blossom server to keep a copy of the blob at `source`, which it fetches itself (BUD-04); its answer must
    /// describe the blob `hash` names.
    fileprivate static func mirror(_ source: URL, hash: String) -> Endpoint {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return Endpoint(
            method: .put,
            path: "mirror",
            body: .json(MirrorRequest(url: source.absoluteString), encoder: encoder)
        ) { body, _ in
            guard try JSONDecoder().decode(BlobDescriptor.self, from: body).sha256 == hash else {
                throw BlossomClient.BlobMismatch()
            }
        }
    }
}

/// What a Blossom server answers an upload or a mirror with: the parts the client checks (BUD-02, BUD-04).
private struct BlobDescriptor: Decodable {
    let sha256: String
    let size: Int
}

/// The body of a mirror request: the URL the server fetches the blob from (BUD-04).
private struct MirrorRequest: Encodable, Sendable {
    let url: String
}
