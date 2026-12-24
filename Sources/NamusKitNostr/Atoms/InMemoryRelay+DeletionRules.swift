extension InMemoryRelay {
    /// The checks a relay's operator chooses to put on deletions (NIP-09), beyond those every relay keeps: a deletion
    /// that names no event and no address, or that names a deletion, is always refused.
    ///
    /// Both checks are on by default. A relay that leaves them off takes what NIP-09 lets through:
    ///
    /// ```swift
    /// let rules = InMemoryRelay.DeletionRules(requiresKinds: false, refusesOtherAuthorsAddresses: false)
    /// let relay = InMemoryRelay(url: URL(string: "wss://relay.example.com")!, deletionRules: rules)
    /// ```
    public struct DeletionRules: Sendable, Hashable {
        /// Whether a deletion must name the kinds it deletes in `k` tags, which NIP-09 asks a client to add. A relay
        /// that doesn't ask takes one with none, and it takes down what it names, of any kind.
        public var requiresKinds: Bool

        /// Whether a deletion that names another author's address is refused. A relay that doesn't refuse it takes it,
        /// and takes down nothing of that author's, as NIP-09 says.
        public var refusesOtherAuthorsAddresses: Bool

        /// Rules with each check on, unless it's turned off.
        ///
        /// - Parameters:
        ///   - requiresKinds: Whether a deletion must name the kinds it deletes; `true` by default.
        ///   - refusesOtherAuthorsAddresses: Whether a deletion that names another author's address is refused; `true`
        ///     by default.
        public init(requiresKinds: Bool = true, refusesOtherAuthorsAddresses: Bool = true) {
            self.requiresKinds = requiresKinds
            self.refusesOtherAuthorsAddresses = refusesOtherAuthorsAddresses
        }
    }
}
