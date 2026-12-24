import Foundation
@testable import NamusKitNostr
import Testing

/// NIP-49's published backup, opened once at its real strength, 2^16, which takes 64 MiB: the one test of this kit
/// that does. `NcryptsecTests` seal and open at 2^4, and read this backup's parts without opening it.
@Suite(.serialized, .timeLimit(.minutes(2)))
struct NcryptsecSlowTests {
    @Test func nip49sPublishedBackupOpensWithItsPassphrase() async throws {
        let key = try await PrivateKey(ncryptsec: NcryptsecTests.publishedBackup, passphrase: "nostr")

        #expect(key.rawRepresentation == (try bytes(NcryptsecTests.publishedKey)))
    }
}
