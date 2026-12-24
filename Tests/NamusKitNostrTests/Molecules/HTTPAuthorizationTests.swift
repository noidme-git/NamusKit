import Foundation
import NamusKitAPI
@testable import NamusKitNostr
import NamusKitTesting
import Testing

/// A credential for one HTTP request (NIP-98): an event of kind 27235 that names the request's URL, its method and its
/// body's SHA-256, signed through a ``NostrSigner`` and carried in the `Authorization` header as `Nostr` and the
/// event's JSON in base64, the standard alphabet with its padding, as a server reads it.
///
/// One test key signs through a ``FakeSigner``, which answers as the key does, or refuses as the test says.
@Suite(.timeLimit(.minutes(1)))
struct HTTPAuthorizationTests {
    /// The key the credentials are signed by: a test key, which protects nothing.
    let signer = FakeSigner(PrivateKey(testSeed: "http-author"))
    /// A request's URL, with a query.
    let url = URL(string: "https://api.example.com/v1/items/42?view=full&sort=new")!

    /// The fields of every tag of `authorization`'s event, in order.
    func tags(of authorization: HTTPAuthorization) -> [[String]] {
        authorization.event.tags.map(\.fields)
    }

    @Test func theEventNamesTheRequestsURLAndMethodByItsSigner() async throws {
        let authorization = try await HTTPAuthorization(url: url, method: .get, createdAt: fixedNow, signedBy: signer)

        #expect(authorization.event.kind.rawValue == 27235)
        #expect(authorization.event.author == signer.publicKey)
        #expect(authorization.event.createdAt == fixedNow)
        #expect(authorization.event.content.isEmpty)
        #expect(tags(of: authorization) == [
            ["u", "https://api.example.com/v1/items/42?view=full&sort=new"],
            ["method", "GET"]
        ])
    }

    @Test("A fragment never reaches the server, so the URL the credential names leaves it out")
    func theURLLeavesOutAFragment() async throws {
        let withFragment = URL(string: "https://api.example.com/v1/items/42?view=full#reviews")!
        let authorization = try await HTTPAuthorization(
            url: withFragment, method: .get, createdAt: fixedNow, signedBy: signer
        )
        #expect(tags(of: authorization).first == ["u", "https://api.example.com/v1/items/42?view=full"])
    }

    @Test("The header is the scheme Nostr, a space, and the event's JSON in standard base64 with its padding")
    func theHeaderCarriesTheEventInBase64() async throws {
        let authorization = try await HTTPAuthorization(url: url, method: .delete, createdAt: fixedNow, signedBy: signer)
        let header = authorization.headerValue

        #expect(header.hasPrefix("Nostr "))
        let credential = String(header.dropFirst("Nostr ".count))
        let alphabet = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=")
        #expect(credential.allSatisfy(alphabet.contains))
        #expect(credential.count.isMultiple(of: 4))
        // Read as a server reads it: strictly, its ID and signature checked.
        let json = try #require(Data(base64Encoded: credential))
        #expect(try Event(parsing: json) == authorization.event)
    }

    @Test func aSignerThatSaysNoMakesNoCredential() async throws {
        let refusing = FakeSigner(PrivateKey(testSeed: "http-author"), answers: [.refusal])
        await #expect(throws: SignerError.refused) {
            try await HTTPAuthorization(url: url, method: .get, createdAt: fixedNow, signedBy: refusing)
        }
    }
}
