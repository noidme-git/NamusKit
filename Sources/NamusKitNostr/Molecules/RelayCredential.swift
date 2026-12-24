import Foundation
import NamusKitCore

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
    /// person who never answers, so one that ignores its cancellation is left to end on its own, and what it makes then
    /// is dropped.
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
        // A login no longer wanted makes no tags and asks no signer. The work below runs on a task of its own, which
        // isn't cancelled until the wait for it is given up, so a caller already cancelled never starts it.
        guard !Task.isCancelled else {
            return Login(publicKey: publicKey, response: .failure(.cancelled), tagsFailure: nil)
        }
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
