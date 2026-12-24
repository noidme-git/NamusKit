extension InMemoryRelay {
    /// The relay's answers, in the words relays commonly use.
    enum Answer {
        /// An event it took.
        static let taken = RelayReason("")
        /// An event it holds already.
        static let duplicate = RelayReason("duplicate: have this event")
        /// An event whose signature isn't its author's.
        static let badSignature = RelayReason("invalid: bad signature")
        /// An event whose ID isn't its content's.
        static let idMismatch = RelayReason("invalid: id mismatch")
        /// An event whose expiry has passed.
        static let expired = RelayReason("invalid: event expired")
        /// A version of a thing older than the one it keeps, or of the same date with a higher ID.
        static let replaced = RelayReason("replaced: have newer event")
        /// An event its author deleted.
        static let deleted = RelayReason("deleted: user requested deletion")
        /// A deletion that names no event and no address.
        static let deletesNothing = RelayReason("invalid: a deletion must name an event or an address")
        /// A deletion that names no kind.
        static let deletesNoKind = RelayReason("invalid: a deletion must name the kinds it deletes")
        /// A deletion that names a deletion.
        static let deletesADeletion = RelayReason("invalid: a deletion can't delete a deletion")
        /// A deletion that names another author's address.
        static let deletesAnotherAuthors = RelayReason("invalid: a deletion can't delete another author's events")
    }
}
