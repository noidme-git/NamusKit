/// How much work a secret sealed with a passphrase takes to open: scrypt's cost, so guessing the passphrase is slow.
///
/// Each step of ``logN`` doubles the memory and the time that sealing, opening and every guess take. ``standard`` uses
/// 64 MiB and ``strong`` 256 MiB, so neither runs where memory is tight, such as in a notification service
/// extension.
public struct PassphraseStrength: Sendable, Hashable {
    /// scrypt's cost as a power of two: N = 2^`logN`, with 1 KiB of memory for each.
    public let logN: UInt8

    /// 2^16, which uses 64 MiB: the default for sealing.
    public static let standard = PassphraseStrength(uncheckedLogN: 16)

    /// 2^18, which uses 256 MiB and four times the time: the most opening allows by default.
    public static let strong = PassphraseStrength(uncheckedLogN: 18)

    /// A strength of 2^`logN`, from ``standard``'s 16 to 24, which uses 16 GiB; `nil` outside that.
    ///
    /// Seal at a higher strength than ``standard`` where the device has the memory, or pass one higher than ``strong``
    /// as the most ``PassphraseSealing/open(_:passphrase:maximumStrength:)`` allows, to open what another app sealed
    /// at that strength.
    public init?(logN: UInt8) {
        guard (Self.standard.logN ... 24).contains(logN) else { return nil }
        self.logN = logN
    }

    /// A strength of 2^`logN`, from 1 to 31, scrypt's range here: tests in this package seal at small strengths, so
    /// they stay quick.
    package init(uncheckedLogN logN: UInt8) {
        precondition((1 ..< 32).contains(logN), "scrypt's logN runs from 1 to 31")
        self.logN = logN
    }
}
