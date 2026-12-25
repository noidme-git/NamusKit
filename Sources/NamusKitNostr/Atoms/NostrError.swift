/// What went wrong with a key, an event, a message or an encrypted payload.
///
/// Every error this kit throws is a `NostrError`, so a `catch` can match its cases directly, but for a
/// ``BlossomClient``'s, which is an HTTP client's and throws NamusKitAPI's `APIError`. The cases carry no keys, content
/// or relay text, so logging one shows only what went wrong.
///
/// A relay's answers aren't errors: a refused event or a closed subscription comes back as a ``PublishOutcome`` or a
/// ``SubscriptionUpdate`` with the relay's ``RelayReason``.
public enum NostrError: Error, Sendable, Hashable {
    /// Key bytes aren't a valid secp256k1 key: not 32 bytes, a private key that's zero or not below the curve order,
    /// or a public key whose x coordinate has no point on the curve.
    case invalidKey

    /// Signature bytes aren't 64 bytes long, or the signature doesn't verify under the event's author.
    case invalidSignature

    /// An event ID isn't 32 bytes, or isn't the SHA-256 of the event's serialization, so the event was changed after
    /// it was signed.
    case invalidEventID

    /// An event was signed with a key other than its author's.
    case authorMismatch

    /// JSON that should be an event isn't one: a field is missing, of the wrong type or out of range, or a tag is
    /// empty or holds something other than strings.
    case malformedEvent

    /// JSON that should be a filter isn't one.
    case malformedFilter

    /// Text that should be a protocol message isn't one: not a JSON array that starts with a known type and holds
    /// the fields that type needs.
    case malformedMessage

    /// A message whose type this kit doesn't read, such as `NEG-MSG`. The type is a protocol word, never content.
    case unsupportedMessage(type: String)

    /// A subscription ID is empty or longer than 64 characters.
    case invalidSubscriptionID

    /// Text isn't valid bech32: longer than NIP-19's 5,000 characters, a character outside its alphabet, mixed case,
    /// a bad checksum, or data of the wrong length; or a link's records (NIP-19) aren't what its kind holds, such as
    /// an `naddr` without its kind or a record that may appear once appearing twice.
    case invalidBech32

    /// The bech32 text is valid but of another kind than asked for, such as an `nsec` where an `npub` belongs.
    case bech32PrefixMismatch(expected: String, found: String)

    /// The bech32 text is valid but names no person, event or address a link can share (NIP-19): a private key's
    /// `nsec`, which only ``PrivateKey/init(nsec:)`` reads, so a pasted link can never import a key, or a kind of text
    /// such as `nrelay` that this kit doesn't read as a link. The prefix is the text's protocol word, never its data.
    case unsupportedEntity(prefix: String)

    /// An address's identifier is longer than the 255 bytes of UTF-8 an `naddr` holds (NIP-19), so it has no link.
    case identifierTooLong

    /// An encrypted payload is of a version this kit doesn't read: not NIP-44 version 2, or a key backup that isn't
    /// NIP-49 version 2.
    case unsupportedVersion

    /// An encrypted payload is too short to be one, isn't base64, or holds text that isn't UTF-8, or a key backup
    /// (NIP-49) isn't 91 bytes or has a strength of 0.
    case malformedPayload

    /// An encrypted payload didn't open: it was changed, or sealed for another conversation; or a key backup didn't:
    /// the passphrase is wrong, or the backup was changed.
    case authenticationFailed

    /// An opened payload's padding is wrong, so it wasn't sealed by a NIP-44 implementation.
    case invalidPadding

    /// Text to seal is empty or longer than the conversation key seals, or a payload holds text longer than it opens
    /// (``ConversationKey/Limits``).
    case invalidPlaintextLength

    /// An event isn't of the kind its place calls for, such as a gift wrap that isn't kind 1059 or a seal that isn't
    /// kind 13.
    case unexpectedKind(Event.Kind)

    /// A gift-wrapped event names an author other than the key that sealed it, so its author can't be trusted.
    case senderMismatch

    /// A deletion request (NIP-09) names nothing to delete, names no kind, names a deletion, or names an address of
    /// another author, whose events no deletion of this author's can take down.
    case invalidDeletion

    /// A request to vanish (NIP-62) names no relay, or names something other than a relay's `ws` or `wss` URL: it
    /// names at least one relay, or every relay.
    case invalidRequestToVanish

    /// A fetch's cursor isn't one this kit gave for the same events: it's longer than 4 KiB, isn't base64url, its
    /// records don't read as a cursor's, it's of another version, or a fetch of other events gave it.
    case invalidCursor

    /// A fetch had no relay to read from: none of the relays it was to read was connected, or every one of them
    /// closed the request instead of sending its stored events. The cursor it was given still holds the place. For a
    /// count, which has an answer for each relay: the relay wasn't connected, or didn't answer in time.
    case noRelayAnswered

    /// The task was cancelled before the work finished, so it gave nothing back: a fetch gives no page, not even one of
    /// the relays that answered first, and the cursor it was given still holds the place; a count gives no relay's
    /// number; and a key backed up or opened with a passphrase (NIP-49) gives no key and no backup.
    case cancelled

    /// A relay doesn't take what was asked of it: it doesn't list the NIP the request needs, such as 45 for a count
    /// or 50 for a count with a search, among those its information supports (NIP-11), or it closed the request. The
    /// NIP is a number, never the request.
    case unsupportedByRelay(nip: Int)

    /// A key backup (NIP-49) was sealed at a higher passphrase strength than opening allows, 2^18 unless the app
    /// allows more, so it wasn't opened: it would take more memory and time than is safe to give it.
    case strengthAboveLimit

    /// Relays haven't taken a request a data wipe's withdraw step sent them, such as a deletion: `refusals` of them
    /// won't take it as it is, and `retries` didn't answer, couldn't be reached, or asked for it again later. The wipe
    /// stays pending, and resuming it sends the same request again to those relays.
    case requestNotTaken(refusals: Int, retries: Int)

    /// A list (NIP-51) holds private items another client sealed in a form this kit doesn't open, such as NIP-04's,
    /// and writing it would replace them: a ``ListEvent`` is written over them only when its caller discards them.
    case unreadableListContent
}
