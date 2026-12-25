import Foundation
import NamusKitIdentity

extension PrivateKey {
    /// The key backed up with `passphrase`, as NIP-49's `ncryptsec`: text a person can keep anywhere, such as on paper
    /// or in a file, which opens only with the passphrase, here or in another Nostr app.
    ///
    /// ```swift
    /// let backup = try await key.ncryptsec(passphrase: passphrase)
    /// // Later, or in another app:
    /// let restored = try await PrivateKey(ncryptsec: backup, passphrase: passphrase)
    /// ```
    ///
    /// NamusKitIdentity's `PassphraseSealing` seals the key: scrypt derives a key from the passphrase, normalised to
    /// NFKC, and a random salt, and XChaCha20-Poly1305 seals it under that, bound to `security`. So the backup is safe
    /// only while the passphrase is strong: anyone who has it can guess at the passphrase as fast as `strength` lets
    /// them. It runs off the caller's actor and takes `strength`'s memory, 64 MiB at the standard strength, and about
    /// as long as one guess at the passphrase does; never call it in a notification service extension, whose memory
    /// limit is far below that. Nothing is logged: neither the key, the passphrase nor the backup.
    ///
    /// - Parameters:
    ///   - passphrase: The passphrase the person chose, in any Unicode form.
    ///   - strength: How much work opening the backup takes, and so each guess at the passphrase: `.standard`, 2^16,
    ///     by default. ``init(ncryptsec:passphrase:maximumStrength:)`` opens up to `.strong`, 2^18, by default, so a
    ///     backup sealed above that opens only where the app allows more work.
    ///   - security: What the app knows of how the key has been handled, which the backup carries in the clear:
    ///     ``KeySecurity/untracked`` by default.
    /// - Returns: The backup: `ncryptsec1`, then 152 more characters.
    /// - Throws: ``NostrError/cancelled`` if the task is cancelled first.
    public func ncryptsec(
        passphrase: String,
        strength: PassphraseStrength = .standard,
        security: KeySecurity = .untracked
    ) async throws(NostrError) -> String {
        let sealed: SealedSecret
        do throws(IdentityError) {
            sealed = try await PassphraseSealing.seal(
                rawRepresentation,
                passphrase: passphrase,
                strength: strength,
                associatedData: Data([security.rawValue])
            )
        } catch .cancelled {
            throw .cancelled
        } catch {
            // XChaCha20-Poly1305 seals with any 32-byte key and 24-byte nonce, which the sealing makes itself.
            preconditionFailure("Sealing a key with a passphrase failed")
        }
        return Ncryptsec.text(of: sealed)
    }

    /// Opens a key backed up with `passphrase`, from its `ncryptsec` form (NIP-49), as this kit or another Nostr app
    /// made it.
    ///
    /// It refuses a backup sealed at more than `maximumStrength` before doing any work, so a backup from elsewhere
    /// can't make it take gigabytes. Like backing up, it runs off the caller's actor, takes the backup's strength in
    /// memory and time, never belongs in a notification service extension, and logs nothing. The backup's key
    /// security byte isn't checked beyond its binding: a backup sealed with any value opens.
    ///
    /// - Parameters:
    ///   - ncryptsec: The backup, `ncryptsec1…`, in lower or upper case.
    ///   - passphrase: The passphrase it was made with, in any Unicode form.
    ///   - maximumStrength: The most work to take on: `.strong`, 2^18, which takes 256 MiB, by default. Pass more only
    ///     where the device has the memory, to open a backup sealed at that strength.
    /// - Throws: ``NostrError/invalidBech32`` for text that isn't bech32,
    ///   ``NostrError/bech32PrefixMismatch(expected:found:)`` for another kind of bech32 text, such as an `nsec`,
    ///   ``NostrError/unsupportedVersion`` for a backup of a version other than NIP-49's 2,
    ///   ``NostrError/malformedPayload`` for one that isn't 91 bytes or has a strength of 0,
    ///   ``NostrError/strengthAboveLimit`` for one sealed above `maximumStrength`, all before any work;
    ///   ``NostrError/cancelled`` if the task is cancelled first; ``NostrError/authenticationFailed`` if the
    ///   passphrase is wrong or the backup was changed; and ``NostrError/invalidKey`` if what opens isn't a key.
    public init(
        ncryptsec: String,
        passphrase: String,
        maximumStrength: PassphraseStrength = .strong
    ) async throws(NostrError) {
        let sealed = try Ncryptsec.sealedSecret(in: ncryptsec)
        let opened: Data
        do throws(IdentityError) {
            opened = try await PassphraseSealing.open(sealed, passphrase: passphrase, maximumStrength: maximumStrength)
        } catch {
            throw Ncryptsec.error(openingWith: error)
        }
        try self.init(rawRepresentation: opened)
    }
}

/// NIP-49's encoding of a private key sealed with a passphrase: bech32 under `ncryptsec`, over 91 bytes.
///
/// The bytes are the version, 2; scrypt's log_n; the 16-byte salt; the 24-byte nonce; the key security byte, which is
/// the associated data; and the 32-byte key sealed, with its 16-byte tag.
enum Ncryptsec {
    /// The bech32 prefix.
    static let prefix = "ncryptsec"
    /// The version NIP-49 defines.
    static let version: UInt8 = 0x02
    /// The bytes an encoding holds.
    static let byteCount = 91

    /// `sealed` as an `ncryptsec`: the key's 32 bytes sealed with the one associated byte, as
    /// ``PrivateKey/ncryptsec(passphrase:strength:security:)`` seals them.
    static func text(of sealed: SealedSecret) -> String {
        let bytes = [version, sealed.logN] + sealed.salt + sealed.nonce + sealed.associatedData + sealed.ciphertext
        return Bech32.encode(bytes, prefix: prefix)
    }

    /// The sealed key an `ncryptsec` holds.
    ///
    /// - Throws: ``NostrError/invalidBech32`` or ``NostrError/bech32PrefixMismatch(expected:found:)`` for text that
    ///   isn't an `ncryptsec`, ``NostrError/malformedPayload`` if it isn't 91 bytes, and
    ///   ``NostrError/unsupportedVersion`` if its version isn't 2.
    static func sealedSecret(in text: String) throws(NostrError) -> SealedSecret {
        let bytes = [UInt8](try Bech32.decode(text, prefix: prefix))
        guard bytes.count == byteCount else { throw .malformedPayload }
        guard bytes[0] == version else { throw .unsupportedVersion }
        return SealedSecret(
            logN: bytes[1],
            salt: Data(bytes[2 ..< 18]),
            nonce: Data(bytes[18 ..< 42]),
            associatedData: Data(bytes[42 ..< 43]),
            ciphertext: Data(bytes[43 ..< byteCount])
        )
    }

    /// What `PassphraseSealing.open` threw, as this kit's error.
    static func error(openingWith error: IdentityError) -> NostrError {
        switch error {
        case .authenticationFailed: .authenticationFailed
        case .strengthAboveLimit: .strengthAboveLimit
        case .cancelled: .cancelled
        // A strength of 0, a nonce not 24 bytes or a ciphertext shorter than a tag; opening throws no other.
        default: .malformedPayload
        }
    }
}
