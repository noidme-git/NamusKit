import CryptoKit
import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitWire

/// A credential for one HTTP request, by the key that signs it (NIP-98): an event of kind 27235 that names the
/// request's URL, its method and the SHA-256 of its body, carried in the request's `Authorization` header as the scheme
/// `Nostr` and the event's JSON in base64.
///
/// A server that checks it knows which key sent the request, and that the credential was made for this one: its URL,
/// method and body, at about this time.
///
/// ```swift
/// let authorization = try await HTTPAuthorization(
///     url: url, method: .put, body: body, createdAt: now, signedBy: signer
/// )
/// request.setValue(authorization.headerValue, forHTTPHeaderField: "Authorization")
/// ```
///
/// Servers take a credential only for a short while around its date, a minute as NIP-98 suggests, so make one for each
/// attempt of a request, never one for all its retries.
public struct HTTPAuthorization: Sendable, Hashable {
    /// The signed credential: kind 27235, by the signer's key, with no content, a `u` tag holding the request's URL, a
    /// `method` tag holding its method and, for a request with a body, a `payload` tag holding the body's SHA-256 in
    /// lowercase hex.
    public let event: Event

    /// The `Authorization` header's value: `Nostr`, a space, then the event's JSON in base64, the standard alphabet
    /// with its padding.
    public var headerValue: String {
        Self.headerValue(carrying: event)
    }

    /// Makes the credential for a request, signed by `signer`.
    ///
    /// - Parameters:
    ///   - url: The request's absolute URL, with its query, as it's sent: a server compares it exactly. A fragment,
    ///     which never reaches the server, is left out.
    ///   - method: The request's method.
    ///   - body: The request's body, whose SHA-256 the credential names; nil, the default, or empty for none.
    ///   - createdAt: The credential's date, in whole seconds: now, for a request sent now.
    ///   - signer: Signs the credential: the key the server learns sent the request.
    /// - Throws: What ``UnsignedEvent/signed(by:)`` throws: the ``SignerError`` that says why the signer didn't sign,
    ///   or ``SignerError/invalidAnswer`` when it signed another event.
    public init(
        url: URL,
        method: HTTPMethod,
        body: Data? = nil,
        createdAt: Date,
        signedBy signer: some NostrSigner
    ) async throws(SignerError) {
        var tags = [
            Event.Tag("u", [String(url.absoluteString.prefix { $0 != "#" })]),
            Event.Tag("method", [method.rawValue])
        ]
        if let body, !body.isEmpty {
            tags.append(Event.Tag("payload", [Hex.encode(Data(SHA256.hash(data: body)))]))
        }
        let unsigned = UnsignedEvent(
            author: signer.publicKey, kind: .httpAuthorization, tags: tags, createdAt: createdAt
        )
        event = try await unsigned.signed(by: signer)
    }

    /// The `Authorization` header's value that carries `event` on the scheme `Nostr`: the one writer of that header in
    /// the package, for every credential that rides on it, as a Blossom server's authorization does too.
    package static func headerValue(carrying event: Event) -> String {
        "Nostr " + Data(event.jsonText.utf8).base64EncodedString()
    }
}

extension SigningMiddleware {
    /// A middleware that gives every attempt a client sends a fresh ``HTTPAuthorization``: made for the request as it
    /// goes, its URL, method and body, dated `now`, and signed by `signer`, so a retry after a long wait isn't refused
    /// for an old credential. For the package's kits that call an API which takes NIP-98, such as a matcher's.
    ///
    /// A signer that doesn't sign stops the attempt before it's sent, with `APIError.signingFailed(_:)` holding its
    /// ``SignerError``; one whose task is cancelled ends it as `APIError.cancelled`.
    ///
    /// - Parameters:
    ///   - signer: Signs every credential: the key the server learns sent the requests.
    ///   - now: The date each credential is made at.
    ///   - log: Where the middleware logs, under "api.signing", what it signed and what it couldn't: never a header.
    package static func httpAuthorization(
        signedBy signer: some NostrSigner,
        now: @escaping @Sendable () -> Date,
        log: Log = .disabled
    ) -> SigningMiddleware {
        SigningMiddleware(
            sign: { request in
                guard let url = request.url else { throw URLError(.badURL) }
                let method = HTTPMethod(rawValue: request.httpMethod ?? HTTPMethod.get.rawValue)
                do throws(SignerError) {
                    let authorization = try await HTTPAuthorization(
                        url: url, method: method, body: request.httpBody, createdAt: now(), signedBy: signer
                    )
                    return ["Authorization": authorization.headerValue]
                } catch .cancelled {
                    // The middleware ends a cancelled signing as it ends a cancelled request.
                    throw CancellationError()
                }
            },
            log: log
        )
    }
}
