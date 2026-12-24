import Foundation
import NamusKitIdentity
@testable import NamusKitNostr
import Testing

/// A private key backed up with a passphrase, as NIP-49's `ncryptsec`: sealed and opened at a small strength, so the
/// suite stays quick. NIP-49's published backup is read here into the sealed parts it holds, which NamusKitIdentity's
/// `PassphraseSealingSlowTests` opens at its real strength, once for the package.
@Suite(.timeLimit(.minutes(1)))
struct NcryptsecTests {
    /// 2^4: a strength no backup should use, which keeps each seal and open to a moment.
    static let quick = PassphraseStrength(uncheckedLogN: 4)

    /// NIP-49's published key and its backup: log_n 16, passphrase "nostr", key security byte 0.
    static let publishedKey = "3501454135014541350145413501453fefb02227e449e57cf4d3a3ce05378683"
    static let publishedBackup = """
        ncryptsec1qgg9947rlpvqu76pj5ecreduf9jxhselq2nae2kghhvd5g7dgjtcxfqtd67p9m0w57lspw8gsq6yphnm8623nsl8xn9j4jdzz84z\
        m3frztj3z7s35vpzmqf6ksu8r89qk5z2zxfmu5gv8th8wclt0h4p
        """

    static let key = PrivateKey()

    /// The bytes `backup` holds, as NIP-49 lays them out: version, log_n, salt, nonce, key security, ciphertext.
    static func contents(of backup: String) throws -> Data {
        try Bech32.decode(backup, prefix: "ncryptsec")
    }

    /// `bytes` as a backup again.
    static func backup(of bytes: Data) -> String {
        Bech32.encode(bytes, prefix: "ncryptsec")
    }

    // MARK: Round trip

    @Test func aKeyBackedUpWithAPassphraseOpensWithIt() async throws {
        let backup = try await Self.key.ncryptsec(passphrase: "correct horse battery", strength: Self.quick)

        #expect(backup.hasPrefix("ncryptsec1"))
        let opened = try await PrivateKey(ncryptsec: backup, passphrase: "correct horse battery")
        #expect(opened.rawRepresentation == Self.key.rawRepresentation)
        #expect(opened.publicKey == Self.key.publicKey)
    }

    @Test func theBackupIsLaidOutAsNIP49Says() async throws {
        let bytes = try Self.contents(of: try await Self.key.ncryptsec(passphrase: "passphrase", strength: Self.quick))

        #expect(bytes.count == 91)
        #expect(bytes[0] == 0x02)
        #expect(bytes[1] == 4)
        // The key security byte, after the 16-byte salt and the 24-byte nonce; then 32 bytes of key and a 16-byte tag.
        #expect(bytes[42] == 2)
    }

    /// Each key security, and the byte NIP-49 gives it.
    static let securityBytes: [(KeySecurity, UInt8)] = [
        (.handledInsecurely, 0), (.notKnownInsecure, 1), (.untracked, 2)
    ]

    @Test(arguments: securityBytes)
    func theBackupCarriesTheKeySecurityByte(security: KeySecurity, byte: UInt8) async throws {
        let backup = try await Self.key.ncryptsec(passphrase: "passphrase", strength: Self.quick, security: security)

        #expect(try Self.contents(of: backup)[42] == byte)
        let opened = try await PrivateKey(ncryptsec: backup, passphrase: "passphrase")
        #expect(opened.rawRepresentation == Self.key.rawRepresentation)
    }

    // MARK: What doesn't open

    @Test func aWrongPassphraseDoesntOpenIt() async throws {
        let backup = try await Self.key.ncryptsec(passphrase: "correct horse battery", strength: Self.quick)

        await #expect(throws: NostrError.authenticationFailed) {
            try await PrivateKey(ncryptsec: backup, passphrase: "correct horse batterY")
        }
    }

    /// A byte of the salt, the nonce, the key security byte, the ciphertext, and the tag's last.
    @Test(arguments: [2, 18, 42, 43, 90])
    func aBackupWithAChangedByteDoesntOpen(at offset: Int) async throws {
        var bytes = try Self.contents(of: try await Self.key.ncryptsec(passphrase: "passphrase", strength: Self.quick))
        bytes[offset] ^= 0x01

        await #expect(throws: NostrError.authenticationFailed) {
            try await PrivateKey(ncryptsec: Self.backup(of: bytes), passphrase: "passphrase")
        }
    }

    @Test func aBackupOfAnotherVersionIsRefused() async throws {
        var bytes = try Self.contents(of: try await Self.key.ncryptsec(passphrase: "passphrase", strength: Self.quick))
        bytes[0] = 0x01

        await #expect(throws: NostrError.unsupportedVersion) {
            try await PrivateKey(ncryptsec: Self.backup(of: bytes), passphrase: "passphrase")
        }
    }

    @Test(arguments: [90, 92])
    func aBackupOfTheWrongLengthIsMalformed(byteCount: Int) async throws {
        var bytes = try Self.contents(of: try await Self.key.ncryptsec(passphrase: "passphrase", strength: Self.quick))
        bytes = byteCount < bytes.count ? bytes.prefix(byteCount) : bytes + Data([0])

        await #expect(throws: NostrError.malformedPayload) {
            try await PrivateKey(ncryptsec: Self.backup(of: bytes), passphrase: "passphrase")
        }
    }

    @Test func aBackupOfStrengthZeroIsMalformed() async throws {
        var bytes = try Self.contents(of: try await Self.key.ncryptsec(passphrase: "passphrase", strength: Self.quick))
        bytes[1] = 0

        await #expect(throws: NostrError.malformedPayload) {
            try await PrivateKey(ncryptsec: Self.backup(of: bytes), passphrase: "passphrase")
        }
    }

    @Test func anNsecIsntABackup() async throws {
        await #expect(throws: NostrError.bech32PrefixMismatch(expected: "ncryptsec", found: "nsec")) {
            try await PrivateKey(ncryptsec: Self.key.nsec, passphrase: "passphrase")
        }
    }

    /// 2^19 would take 512 MiB, past ``PassphraseStrength/strong``'s 2^18, the most a backup is opened at: it's refused
    /// before any work, so this is quick.
    @Test func aBackupSealedAboveTheStrongStrengthIsRefusedBeforeAnyWork() async throws {
        var bytes = try Self.contents(of: try await Self.key.ncryptsec(passphrase: "passphrase", strength: Self.quick))
        bytes[1] = 19

        await #expect(throws: NostrError.strengthAboveLimit) {
            try await PrivateKey(ncryptsec: Self.backup(of: bytes), passphrase: "passphrase")
        }
    }

    @Test func theMostWorkOpeningTakesOnIsTheAppsToSet() async throws {
        let backup = try await Self.key.ncryptsec(passphrase: "passphrase", strength: Self.quick)

        await #expect(throws: NostrError.strengthAboveLimit) {
            try await PrivateKey(
                ncryptsec: backup, passphrase: "passphrase", maximumStrength: PassphraseStrength(uncheckedLogN: 3)
            )
        }
        let opened = try await PrivateKey(ncryptsec: backup, passphrase: "passphrase", maximumStrength: Self.quick)
        #expect(opened.publicKey == Self.key.publicKey)
    }

    // MARK: Cancellation

    @Test func aCancelledTaskStopsBackingUpAndOpeningWithTheCancelledError() async throws {
        let backup = try await Self.key.ncryptsec(passphrase: "passphrase", strength: Self.quick)
        let sealing = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await Self.key.ncryptsec(passphrase: "passphrase", strength: Self.quick)
        }
        let opening = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await PrivateKey(ncryptsec: backup, passphrase: "passphrase")
        }

        await #expect(throws: NostrError.cancelled) { try await sealing.value }
        await #expect(throws: NostrError.cancelled) { try await opening.value }
    }

    // MARK: NIP-49's published backup, read without opening it

    @Test func nip49sPublishedBackupReadsAsTheSealedPartsItHolds() throws {
        let sealed = try Ncryptsec.sealedSecret(in: Self.publishedBackup)

        #expect(sealed == SealedSecret(
            logN: 16,
            salt: try bytes("52d7c3f8580e7b41953381e5bc49646b"),
            nonce: try bytes("c33f02a7dcaac8bdd8da23cd449783240b6ebc12edeea7bf"),
            associatedData: Data([KeySecurity.handledInsecurely.rawValue]),
            ciphertext: try bytes("b8e8803440de7b3e9519c3e734cb2ac9a211ea2dc52312e5117a11a3022d813a"
                + "b438719ca0b504a1193be510c3aee776")
        ))
    }

    @Test func nip49sPublishedBackupIsWrittenBackLetterForLetter() throws {
        #expect(Ncryptsec.text(of: try Ncryptsec.sealedSecret(in: Self.publishedBackup)) == Self.publishedBackup)
    }
}
