import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitMedia
import NamusKitNostr

/// A ``PhotoHost`` on Blossom servers, which keep files under the SHA-256 of their bytes: it publishes a prepared photo
/// and its thumbnail through NamusKitNostr's `BlossomClient`, each file with a kind-24242 authorization the signer
/// signs, and takes them down again.
///
/// To publish, it makes the seam's check first, ``PhotoHost/checkPublishable(_:)``, so a photo that keeps metadata is
/// `MediaError.metadataNotRemoved` before any request. Then, for the photo and then its thumbnail:
///
/// 1. It hashes the file with `ContentHash`.
/// 2. It asks the first server whether it keeps the file already (`HEAD /<sha256>`), and sends nothing more when it
///    does, so a photo published again, or a publish tried again after it failed partway, sends only what's missing.
/// 3. Otherwise it asks whether the server would take the file (BUD-06), uploads it with an authorization for that
///    file alone (`t upload`, `x <sha256>` and a short `expiration`), and checks that the server's answer describes
///    those bytes, refusing the server's copy otherwise.
/// 4. When it keeps more than one copy, it asks each next server whether it keeps the file, and asks one that doesn't
///    to copy it from the first (BUD-04).
///
/// The photo's address is its file's on the first server. Taking it down deletes the photo and its thumbnail, by their
/// hashes, from every server the host publishes to (`DELETE /<sha256>`, `t delete`), so copies go too; one a server no
/// longer keeps counts as gone, so a takedown can be tried again. A server's file is never changed, so a photo is
/// resized and stripped of metadata on the device first, as `PhotoProcessor` does.
///
/// Which servers it publishes to, how many copies it keeps and which signer signs are the app's, and the kit names
/// none: a marketplace's host signs with the seller's own key, so the photos are theirs to take down; another app may
/// sign with a key made for its photos alone.
///
/// ```swift
/// let servers = [photoServer, spareServer]
/// let host = BlossomPhotoHost(
///     client: BlossomClient(servers: servers, log: log), servers: servers, signer: signer, copies: 2, log: log
/// )
/// let photo = try await PhotoProcessor(log: log).prepare(.file(pickedURL), settings: .standard)
/// let hosted = try await host.publish(photo)
/// ```
///
/// The servers' answers become `MediaError`'s host cases:
///
/// | The answer | The error |
/// |---|---|
/// | 429 (Too Many Requests) | `rateLimited(retryAfter:)`, with the wait its `Retry-After` names |
/// | 401 (Unauthorized), 403 (Forbidden), or a signer that doesn't sign | `unauthorized` |
/// | 413 (Content Too Large) | `tooLarge` |
/// | another 5xx status, a failed connection, or no answer in time | `hostUnavailable` |
/// | another refusal, or an answer that describes other bytes | `hostRefused` |
/// | the task cancelled | `cancelled` |
public struct BlossomPhotoHost: PhotoHost {
    private let client: BlossomClient
    private let servers: [URL]
    private let signer: any NostrSigner
    private let copies: Int
    private let log: Log

    /// Creates a host that publishes to `servers` through `client`, signed by `signer`.
    ///
    /// - Parameters:
    ///   - client: The Blossom client requests go through, on the network route and with the retries it was given.
    ///   - servers: The servers photos are published to, the first one's address theirs, then those that keep the
    ///     copies, in order: each one of `client`'s servers.
    ///   - signer: Signs each file's authorizations: the key a server keeps the files as, which takes them down.
    ///   - copies: How many servers keep each file, the first included: 1 by default.
    ///   - log: Where the host logs, under "media-nostr", what it publishes and takes down and what fails: sizes,
    ///     counts and errors, never a file's hash, its address or a server. Its requests log under the client's
    ///     categories.
    /// - Precondition: `servers` isn't empty, each is one of `client`'s servers, and `copies` is from 1 to their count.
    public init(
        client: BlossomClient,
        servers: [URL],
        signer: some NostrSigner,
        copies: Int = 1,
        log: Log = .disabled
    ) {
        precondition(servers.isEmpty == false, "A photo host needs a server to publish to")
        precondition(
            servers.allSatisfy { client.servers.contains($0) },
            "A photo host publishes only to servers its client may reach"
        )
        precondition((1...servers.count).contains(copies), "A photo host keeps from one copy to one on each server")
        self.client = client
        self.servers = servers
        self.signer = signer
        self.copies = copies
        var log = log
        log.category = "media-nostr"
        self.log = log
    }

    /// Publishes `photo`, and its thumbnail when it has one, on the first server, with a copy on each next server
    /// up to the host's count, and says where the first server keeps them.
    ///
    /// - Throws: `MediaError.metadataNotRemoved` for a photo that keeps metadata, before any request; a host case when
    ///   a server doesn't keep a file, as the type's documentation lists; and `MediaError.cancelled`.
    public func publish(_ photo: PreparedPhoto) async throws(MediaError) -> HostedPhoto {
        do throws(MediaError) {
            try checkPublishable(photo)
            let image = try await keep(photo.image)
            var thumbnail: Kept?
            if let file = photo.thumbnail {
                thumbnail = try await keep(file)
            }
            log.info(
                "Published a photo of \(photo.image.data.count) bytes and \(thumbnail == nil ? 0 : 1) thumbnail(s) "
                    + "on \(copies) server(s)"
            )
            return HostedPhoto(
                url: image.url,
                thumbnailURL: thumbnail?.url,
                contentHash: image.hash,
                thumbnailHash: thumbnail?.hash,
                pixelSize: photo.image.pixelSize,
                mimeType: photo.image.format.mimeType,
                byteCount: photo.image.data.count
            )
        } catch {
            log.write("Couldn't publish a photo: \(error)", at: error.logLevel)
            throw error
        }
    }

    /// Takes down `photo` and its thumbnail from every server the host publishes to, by their hashes.
    ///
    /// - Throws: A host case when a server doesn't delete a file, as the type's documentation lists, and
    ///   `MediaError.cancelled`. Files deleted before it are gone; trying again deletes the rest.
    public func remove(_ photo: HostedPhoto) async throws(MediaError) {
        let hashes = [photo.contentHash] + (photo.thumbnailHash.map { [$0] } ?? [])
        do throws(APIError) {
            for server in servers {
                for hash in hashes {
                    try await client.delete(server.appending(path: hash.hexEncodedString()), signedBy: signer)
                }
            }
        } catch {
            let error = MediaError(hostFailure: error)
            log.write("Couldn't take down a photo: \(error)", at: error.logLevel)
            throw error
        }
        log.info("Took down a photo and \(hashes.count - 1) thumbnail(s) from \(servers.count) server(s)")
    }
}

extension BlossomPhotoHost {
    /// Where the first server keeps a file, and the file's hash.
    private struct Kept {
        let url: URL
        let hash: ContentHash
    }

    /// Makes sure the first server and each next one up to the host's count keep `file`, sending only what one
    /// doesn't have: the file to the first, and to the others a request to copy it from there.
    private func keep(_ file: EncodedImage) async throws(MediaError) -> Kept {
        let hash = ContentHash(of: file.data)
        let name = hash.hexEncodedString()
        let source = servers[0].appending(path: name)
        do throws(APIError) {
            if try await isKept(source, byteCount: file.data.count) == false {
                _ = try await client.upload(
                    file.data, contentType: file.format.mimeType, to: servers[0], signedBy: signer
                )
            }
            for server in servers[1..<copies] {
                if try await isKept(server.appending(path: name), byteCount: file.data.count) == false {
                    _ = try await client.mirror(source, to: server, signedBy: signer)
                }
            }
        } catch {
            throw MediaError(hostFailure: error)
        }
        return Kept(url: source, hash: hash)
    }

    /// Whether the server keeps the file at `url`, of `byteCount` bytes, already: noted in the log when it does.
    private func isKept(_ url: URL, byteCount: Int) async throws(APIError) -> Bool {
        guard try await client.exists(url) else { return false }
        log.debug("A server keeps a file of \(byteCount) bytes already: not sending it again")
        return true
    }
}

extension MediaError {
    /// The host case for a Blossom server's answer, or a request that never got one, as ``BlossomPhotoHost`` lists.
    fileprivate init(hostFailure error: APIError) {
        switch error {
        case .cancelled:
            self = .cancelled
        case .connectionFailed, .timedOut, .routeUnavailable:
            self = .hostUnavailable
        case .signingFailed, .credentialUnavailable:
            self = .unauthorized
        case .unacceptableStatus(let response, _):
            switch response.statusCode {
            case 401, 403: self = .unauthorized
            case 413: self = .tooLarge
            case 429: self = .rateLimited(retryAfter: error.retryAfter)
            case 500...599: self = .hostUnavailable
            default: self = .hostRefused
            }
        case .invalidURL, .encodingFailed, .decodingFailed, .responseTooLarge:
            self = .hostRefused
        }
    }
}
