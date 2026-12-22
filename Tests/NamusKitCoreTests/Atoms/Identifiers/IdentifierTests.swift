import Foundation
import Testing
@testable import NamusKitCore

/// The one check every kit's identifiers pass, by where they go.
struct IdentifierTests {
    /// Text of `byteCount` bytes of UTF-8, one byte to a character.
    static func text(byteCount: Int) -> String {
        String(repeating: "a", count: byteCount)
    }

    // MARK: The check

    @Test("An identifier sent on a wire holds 1 to 128 bytes of UTF-8", arguments: [1, 64, 128])
    func wireAdmits(byteCount: Int) {
        #expect(IdentifierLimits.wire.admits(Self.text(byteCount: byteCount)))
    }

    @Test("An identifier sent on a wire is refused when empty or longer than 128 bytes", arguments: [0, 129, 4_096])
    func wireRefuses(byteCount: Int) {
        #expect(IdentifierLimits.wire.admits(Self.text(byteCount: byteCount)) == false)
    }

    @Test("The wire's limit counts bytes of UTF-8, not characters")
    func wireCountsBytes() {
        // "é" is two bytes of UTF-8, and "👋" four: 64 and 32 of them fill the 128 bytes.
        #expect(IdentifierLimits.wire.admits(String(repeating: "\u{E9}", count: 64)))
        #expect(IdentifierLimits.wire.admits(String(repeating: "\u{E9}", count: 64) + "a") == false)
        #expect(IdentifierLimits.wire.admits(String(repeating: "\u{1F44B}", count: 32)))
        #expect(IdentifierLimits.wire.admits(String(repeating: "\u{1F44B}", count: 33)) == false)
    }

    @Test("An identifier kept on the device holds any text but the empty one", arguments: [1, 128, 199, 4_096])
    func deviceAdmits(byteCount: Int) {
        // 199 bytes: "about:", a key's 64 hex digits, ":" and a subject of 128 bytes.
        #expect(IdentifierLimits.device.admits(Self.text(byteCount: byteCount)))
    }

    @Test("An identifier kept on the device is refused when empty")
    func deviceRefusesEmptyText() {
        #expect(IdentifierLimits.device.admits("") == false)
    }
}
