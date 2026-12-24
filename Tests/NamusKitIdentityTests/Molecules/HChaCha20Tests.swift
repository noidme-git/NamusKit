import Foundation
@testable import NamusKitIdentity
import Testing

/// HChaCha20 against the XChaCha draft (draft-irtf-cfrg-xchacha-03), section 2.2.1.
struct HChaCha20Tests {
    @Test("HChaCha20 derives the draft's subkey from its key and 16-byte nonce", .tags(.knownAnswer))
    func derivesTheDraftsSubkey() throws {
        let subkey = HChaCha20.subkey(key: Data(0 ..< 32), nonce: try Data(hex: "000000090000004a0000000031415927"))
        #expect(subkey == (try Data(hex: "82413b4227b27bfed30e42508a877d73a0f9e4d58a74a853c12ec41326d3ecdc")))
    }
}
