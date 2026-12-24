import Foundation
@testable import NamusKitIdentity
import Testing

/// scrypt against RFC 7914, section 12, at the small costs it publishes; its 2^20 vector is left out, as is 2^14, so
/// the everyday run stays quick. PassphraseSealingSlowTests runs the real strength once.
struct ScryptTests {
    @Test("scrypt derives RFC 7914's key for an empty passphrase and salt at N = 16, r = 1, p = 1",
          .tags(.knownAnswer))
    func derivesTheFirstVector() throws {
        let key = try Scrypt.deriveKey(
            from: Data(),
            salt: Data(),
            logN: 4,
            blockSize: 1,
            parallelism: 1,
            byteCount: 64
        )
        #expect(key == (try Data(hex: "77d6576238657b203b19ca42c18a0497f16b4844e3074ae8dfdffa3fede21442"
            + "fcd0069ded0948f8326a753a0fc81f17e8d3e0fb2e0d3628cf35e20c38d18906")))
    }

    @Test("scrypt derives RFC 7914's key for \"password\" and \"NaCl\" at N = 1,024, r = 8, p = 16",
          .tags(.knownAnswer))
    func derivesTheSecondVector() throws {
        let key = try Scrypt.deriveKey(
            from: Data("password".utf8),
            salt: Data("NaCl".utf8),
            logN: 10,
            blockSize: 8,
            parallelism: 16,
            byteCount: 64
        )
        #expect(key == (try Data(hex: "fdbabe1c9d3472007856e7190d01e9fe7c6ad7cbc8237830e77376634b373162"
            + "2eaf30d92e22a3886ff109279d9830dac727afb94a83ee6d8360cbdfa2cc0640")))
    }

    @Test("scrypt checks for cancellation between rounds and stops at the first that finds it")
    func stopsBetweenRounds() {
        var checks = 0
        #expect(throws: IdentityError.cancelled) {
            try Scrypt.deriveKey(from: Data("passphrase".utf8), salt: Data(count: 16), logN: 8) {
                checks += 1
                return checks == 3
            }
        }
        // N = 256 gives 512 rounds, each checked; it stopped at the third.
        #expect(checks == 3)
    }
}
