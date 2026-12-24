import Foundation
import NamusKitCore
import NamusKitIdentity

/// The proof tags a credential's login carries beside NIP-42's own, made for each challenge: a ``RelayCredential``'s
/// way to prove more than the key, such as that the app is genuine.
///
/// It's called once for each challenge the credential answers, with what the login answers, and its tags follow the
/// login's `relay` and `challenge` tags. When it throws, the login goes without them, and the relay decides. Its
/// work counts towards the login's time: when it and the signer haven't finished within the relay's
/// ``Relay/Configuration/credentialTimeout``, the key counts as refused. A login no longer wanted, as then or when its
/// socket goes, is cancelled: end promptly, and pass the cancellation on to what you await. The relay doesn't wait for
/// tags that ignore it, and drops what they make late.
///
/// Bind a proof to the context's relay as well as its challenge: a relay chooses its challenge, so it could pass on one
/// another relay sent it, to present the proof there. The tags go to the relay as they are, and are never logged.
public typealias LoginTags = @Sendable (LoginContext) async throws -> [Event.Tag]

/// What one login answers (NIP-42): the relay that challenged the client, its challenge, and the key that logs in.
public struct LoginContext: Sendable, Hashable {
    /// The relay's URL, which the login's `relay` tag holds.
    public let relay: URL

    /// The relay's challenge, which the login's `challenge` tag holds.
    public let challenge: String

    /// The public key that logs in: the login's author.
    public let publicKey: PublicKey

    /// Creates what a login answers, as a relay gives it to ``LoginTags``, such as to test an app's own.
    public init(relay: URL, challenge: String, publicKey: PublicKey) {
        self.relay = relay
        self.challenge = challenge
        self.publicKey = publicKey
    }
}

/// A key a ``Relay`` presents when the relay challenges the client for credentials (NIP-42): the signer that signs
/// each login, and the proof tags the logins carry beside NIP-42's own, if any.
///
/// ```swift
/// let credential = RelayCredential(signer: LocalSigner(key)) { context in
///     [Event.Tag("proof", [try await proof(for: context.challenge)])]
/// }
/// await relay.setCredentials([credential])
/// ```
///
/// A signer kept elsewhere may take a while to sign, or say no: the relay holds what it refused for want of
/// credentials meanwhile, and a key whose signer doesn't sign in time counts as refused.
public struct RelayCredential: Sendable {
    /// Signs each login, as the key's author.
    let signer: any NostrSigner
    /// The proof tags each login carries beside NIP-42's own.
    let loginTags: LoginTags?

    /// Creates a credential.
    ///
    /// - Parameters:
    ///   - signer: Signs each login. The relay learns its public key, so give only keys whose events the relay should
    ///     serve.
    ///   - loginTags: Makes the proof tags each login carries beside NIP-42's own, for each challenge; none by default.
    public init(signer: any NostrSigner, loginTags: LoginTags? = nil) {
        self.signer = signer
        self.loginTags = loginTags
    }

    /// The key the credential presents: its signer's.
    var publicKey: PublicKey {
        signer.publicKey
    }
}

extension RelayCredential {
    /// A credential whose logins carry a proof that they come from a real install of the app on a real device (App
    /// Attest), for a relay that checks one: NamusKitIdentity's `InstallAttestation` makes each proof.
    ///
    /// ```swift
    /// let attestation = InstallAttestation(secrets: keychain, key: "relay-attestation.main")
    /// await relay.setCredentials([.attested(signer: LocalSigner(key), attestation: attestation, label: label)])
    /// ```
    ///
    /// Each login carries one tag beside NIP-42's: `[tagName, kind, keyID, proof]`. The kind is `attestation` while the
    /// relay doesn't know the install's key and `assertion` once it does, the key ID is the one App Attest gave, and
    /// the proof is Apple's attestation object or the key's assertion, in base64. Each is over the SHA-256 of client
    /// data the relay builds itself, its fields joined by a newline, none at the end:
    ///
    /// - an attestation's: `label`, `attestation`, the relay's URL and the key ID;
    /// - an assertion's: `label`, `assertion`, the relay's URL, the challenge and the login's public key in hex.
    ///
    /// The URL is the one the login's `relay` tag holds, so a proof names the relay as well as the challenge: a relay
    /// can't pass a challenge another relay sent it, and present the proof it gets there.
    ///
    /// The login goes without the tag, for the relay to decide, on a device that can't attest, such as a simulator or
    /// a Mac, and when the proof fails, as when Apple can't be reached or the key is reset while it's being made; the
    /// relay logs the error by its type. Each challenge makes one assertion, on the device, without a trip to Apple,
    /// as each makes one signature; the attestation goes to Apple once, and is given again until the relay knows the
    /// key. Nothing about the proof is logged.
    ///
    /// The app tells the attestation what the relay answers, from the relay's own report, such as a message on
    /// ``Relay/otherFrames``: `serverKnowsKey(_:)` once it accepted the attestation, and `reset()` when it doesn't know
    /// the key. Give the credential only to the relay that checks it, with an attestation kept for that relay and
    /// account alone: every login shows the key ID, which a relay could tie the logins it sees together by, and a
    /// relay that doesn't know the key turns each proof back into an attestation. Take the credential off the relay
    /// before the attestation's wipe step runs, so that no login asks for a proof after it.
    ///
    /// - Parameters:
    ///   - signer: Signs each login. The relay learns its public key.
    ///   - attestation: Makes each proof, and keeps the install's key and its attestation.
    ///   - tagName: The name of the tag the proof goes in, which the relay reads: `attest` by default.
    ///   - label: The name and version of the agreement between the app and the relay, the client data's first field,
    ///     which keeps one app's proofs from passing as another's: `nostr-attest-v1` by default.
    public static func attested(
        signer: any NostrSigner,
        attestation: InstallAttestation,
        tagName: String = "attest",
        label: String = "nostr-attest-v1"
    ) -> RelayCredential {
        RelayCredential(signer: signer) { context in
            let relay = context.relay.absoluteString
            let proof = try await attestation.proof(
                attestationData: { keyID in .attestation(label: label, server: relay, keyID: keyID) },
                assertionData: .assertion(
                    label: label,
                    server: relay,
                    challenge: context.challenge,
                    loginKey: context.publicKey.hexEncodedString()
                )
            )
            return proof.map { [Event.Tag(tagName, $0.tagValues)] } ?? []
        }
    }
}

extension InstallAttestation.Proof {
    /// The proof as an attested login's tag holds it after the tag's name: its kind, its key's ID, and its data in
    /// base64.
    fileprivate var tagValues: [String] {
        switch self {
        case let .attestation(keyID, data): ["attestation", keyID, data.base64EncodedString()]
        case let .assertion(keyID, data): ["assertion", keyID, data.base64EncodedString()]
        }
    }
}

extension RelayCredential {
    /// What came of one credential's login to a challenge.
    struct Login: Sendable {
        /// The key that logs in.
        let publicKey: PublicKey
        /// The login, signed, or why its signer didn't sign it.
        let response: Result<Event, SignerError>
        /// What the credential's login tags threw, when they did: the login goes without them.
        let tagsFailure: (any Error)?
    }

    /// The credentials one socket presents, of `credentials`: the first given for each key, and at most `limit`, in the
    /// order they're given.
    static func presentable(_ credentials: [RelayCredential], limit: Int) -> [RelayCredential] {
        var keys = Set<PublicKey>()
        var presented: [RelayCredential] = []
        for credential in credentials {
            guard presented.count < limit else { break }
            if keys.insert(credential.publicKey).inserted {
                presented.append(credential)
            }
        }
        return presented
    }

    /// Signs the logins of `credentials` to `challenge` at once, and hands each to `answered` as it's done, the first
    /// done first, so a slow signer holds up no other key; returns once every one is.
    ///
    /// Cancelling it ends it at once: the logins still being made fail with ``SignerError/cancelled``, and their
    /// signers and login tags are cancelled, or never asked. Those are code an app passes in, such as a bridge to a
    /// person who never answers, so one that ignores its cancellation is left to end on its own, on `stopwatch`'s
    /// clock, and what it makes then is dropped.
    static func logIn( // swiftlint:disable:this function_parameter_count - a challenge, its clock, and where logins go
        _ credentials: [RelayCredential],
        to relay: URL,
        challenge: String,
        at date: Date,
        on stopwatch: Stopwatch,
        answered: @escaping @Sendable (Login) async -> Void
    ) async {
        await withDiscardingTaskGroup { group in
            for credential in credentials {
                group.addTask {
                    await answered(await credential.login(to: relay, challenge: challenge, at: date, on: stopwatch))
                }
            }
        }
    }

    /// The login that presents this credential to `relay` for `challenge`, made while the caller waits for it, and
    /// failed with ``SignerError/cancelled`` at once when the caller is cancelled, whatever its signer and login tags
    /// do then.
    private func login(to relay: URL, challenge: String, at date: Date, on stopwatch: Stopwatch) async -> Login {
        do throws(SignerError) {
            return try await Deadline.run(
                within: nil,
                on: stopwatch,
                orThrow: { _ in .cancelled },
                { () async throws(SignerError) -> Login in await makeLogin(to: relay, challenge: challenge, at: date) }
            )
        } catch {
            return Login(publicKey: publicKey, response: .failure(error), tagsFailure: nil)
        }
    }

    /// The login that presents this credential to `relay` for `challenge` (NIP-42): kind 22242, dated `date`, with the
    /// relay's URL and the challenge as its first tags, then the credential's own, signed by its signer.
    private func makeLogin(to relay: URL, challenge: String, at date: Date) async -> Login {
        var tags = [Event.Tag("relay", [relay.absoluteString]), Event.Tag("challenge", [challenge])]
        var tagsFailure: (any Error)?
        if let loginTags {
            do {
                tags += try await loginTags(LoginContext(relay: relay, challenge: challenge, publicKey: publicKey))
            } catch {
                tagsFailure = error
            }
        }
        // A login no longer wanted asks no signer, which may be a person, to sign it.
        guard !Task.isCancelled else {
            return Login(publicKey: publicKey, response: .failure(.cancelled), tagsFailure: tagsFailure)
        }
        let login = UnsignedEvent(author: publicKey, kind: .challengeResponse, tags: tags, createdAt: date)
        let response: Result<Event, SignerError>
        do throws(SignerError) {
            response = .success(try await login.signed(by: signer))
        } catch {
            response = .failure(error)
        }
        return Login(publicKey: publicKey, response: response, tagsFailure: tagsFailure)
    }
}
