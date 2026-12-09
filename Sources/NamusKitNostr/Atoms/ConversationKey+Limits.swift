extension ConversationKey {
    /// How long a text a conversation key seals and opens may be, in bytes of UTF-8.
    ///
    /// NIP-44 version 2 writes a text's length before it: in two bytes up to 65,535 bytes, and from 65,536 bytes in
    /// six, two zero bytes then four for the length, up to 4,294,967,295 bytes. Readers written before the six-byte
    /// form open only the two-byte one. The specification leaves each implementation to set its own maximum, so these
    /// limits are this kit's, and an app can move them:
    ///
    /// - By default a key seals at most 65,535 bytes, so every version 2 reader opens what it sends. Raise
    ///   ``maximumSealedLength`` to seal longer text, in the six-byte form, for readers that open it.
    /// - By default a key opens up to 1 MiB of text, in either form, as newer clients seal it. A payload that would
    ///   hold more is refused before it's decoded, so a large one costs little to refuse.
    ///
    /// ```swift
    /// let limits = ConversationKey.Limits(maximumSealedLength: 256 * 1024)
    /// let key = try ConversationKey(privateKey: me, publicKey: friend, limits: limits)
    /// ```
    public struct Limits: Sendable, Hashable {
        /// The most bytes of text a two-byte length carries, which every NIP-44 version 2 reader opens.
        static let longestShortLength = Int(UInt16.max)

        /// The most bytes of text the six-byte length carries, and so the highest either limit can be.
        static let longestLength = Int(UInt32.max)

        /// The longest text the key seals, in bytes of UTF-8: 65,535 by default. Text longer than 65,535 bytes is
        /// sealed with the six-byte length, which readers written before it can't open.
        public let maximumSealedLength: Int

        /// The longest text the key opens, in bytes of UTF-8: 1 MiB by default, more than a payload in the largest
        /// message NamusKitRealtime's sockets take by default can hold.
        public let maximumOpenedLength: Int

        /// Creates limits. Each is kept within 1 and 4,294,967,295 bytes, the most NIP-44's six-byte length carries.
        ///
        /// - Parameters:
        ///   - maximumSealedLength: The longest text sealed; 65,535 bytes by default.
        ///   - maximumOpenedLength: The longest text opened; 1 MiB by default.
        public init(maximumSealedLength: Int = 65_535, maximumOpenedLength: Int = 1_048_576) {
            self.maximumSealedLength = min(max(maximumSealedLength, 1), Self.longestLength)
            self.maximumOpenedLength = min(max(maximumOpenedLength, 1), Self.longestLength)
        }
    }
}
