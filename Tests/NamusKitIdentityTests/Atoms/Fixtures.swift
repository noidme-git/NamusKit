import NamusKitIdentity

extension PassphraseStrength {
    /// 2^4: 16 KiB of memory, so a test seals and opens in an instant. Apps can't seal this weakly.
    static let quick = PassphraseStrength(uncheckedLogN: 4)
}
