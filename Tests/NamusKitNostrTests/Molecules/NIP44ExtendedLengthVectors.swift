// Text of 65,536 bytes and more, sealed by nostr-tools 2.26.1 (github.com/nbd-wtf/nostr-tools, Unlicense) with
// NIP-44's six-byte length, which the published vectors don't cover yet. Like the published long messages, each gives
// its pattern and checksums: sealing the text with the nonce must give nostr-tools' payload, byte for byte.
// swiftlint:disable line_length large_tuple

/// Long texts sealed by nostr-tools with NIP-44's six-byte length.
enum NIP44ExtendedLengthVectors {
    static let longMessages: [(conversationKey: String, nonce: String, pattern: String, repeatCount: Int, plaintextSHA256: String, payloadSHA256: String)] = [
        // 65,536 bytes: the shortest text the six-byte length carries.
        ("8fc262099ce0d0bb9b89bac05bb9e04f9bc0090acc181fef6840ccee470371ed", "a46bcb2c943cd6bb717588c9e5a7e738edf6ed14ec5f5344caa6ef56f0b9cff7", "x", 65536, "1f8745f0d2d1387ec1af2211a3cf417b2e9e885e853472649c1d979d0e9370e3", "bbf7ad936a77e1c34240b26324c859d55dfe67d9f6faeedef244df1643b2a0d0"),
        // 100,000 bytes, four to a character, padded to 114,688.
        ("7fc540779979e472bb8d12480b443d1e5eb1098eae546ef2390bee499bbf46be", "44905e82105c20de9a2f6cd385a0d541e6bcc10601d12481ff3a7575dc622033", "\u{1F984}", 25000, "e84083bc436d0aeb93d79a4778d4d9d7fc328a183a318588602db327daeac7d6", "527917f8330ca3ac6b94bdef662bc0e36795b282cbd87f261a95b2c2f4f64a6d")
    ]
}
// swiftlint:enable line_length large_tuple
