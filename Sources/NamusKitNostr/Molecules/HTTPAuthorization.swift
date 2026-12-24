import Foundation
import NamusKitAPI

/// A credential for one HTTP request, by the key that signs it (NIP-98): an event of kind 27235 that names the
/// request's URL and its method, carried in the request's `Authorization` header as the scheme `Nostr` and the event's
/// JSON in base64.
///
/// A server that checks it knows which key sent the request, and that the credential was made for this one: its URL
/// and method, at about this time.
///
/// ```swift
/// let authorization = try await HTTPAuthorization(url: url, method: .delete, createdAt: now, signedBy: signer)
/// request.setValue(authorization.headerValue, forHTTPHeaderField: "Authorization")
/// ```
///
/// Servers take a credential only for a short while around its date, a minute as NIP-98 suggests, so make one for each
/// attempt of a request, never one for all its retries.
public struct HTTPAuthorization: Sendable, Hashable {
    /// The signed credential: kind 27235, by the signer's key, with no content, a `u` tag holding the request's URL and
    /// a `method` tag holding its method.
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
    ///   - createdAt: The credential's date, in whole seconds: now, for a request sent now.
    ///   - signer: Signs the credential: the key the server learns sent the request.
    /// - Throws: What ``UnsignedEvent/signed(by:)`` throws: the ``SignerError`` that says why the signer didn't sign, or
    ///   ``SignerError/invalidAnswer`` when it signed another event.
    public init(
        url: URL,
        method: HTTPMethod,
        createdAt: Date,
        signedBy signer: some NostrSigner
    ) async throws(SignerError) {
        let tags = [
            Event.Tag("u", [String(url.absoluteString.prefix { $0 != "#" })]),
            Event.Tag("method", [method.rawValue])
        ]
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
