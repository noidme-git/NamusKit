import NamusKitNostr
import NamusKitPlaces

/// How one feed's body is written into a Nostr event and read back: the part of an area post's event that is the
/// feed's own, such as a notice's text, or a listing's price and photos.
///
/// ```swift
/// struct Notice: Sendable, Hashable { var text: String }
///
/// struct NoticeCodec: AreaEventCodec {
///     var kinds: Set<Event.Kind> { [.textNote] }
///
///     func kind(for persistence: AreaPost<Notice>.Persistence) throws(AreaPostError) -> Event.Kind {
///         guard persistence == .stored else { throw .unsupported }
///         return .textNote
///     }
///
///     func encode(_ notice: Notice) throws(AreaPostError) -> (content: String, tags: [Event.Tag]) {
///         (notice.text, [])
///     }
///
///     func decode(_ event: Event) -> Notice? {
///         event.content.isEmpty ? nil : Notice(text: event.content)
///     }
/// }
/// ```
///
/// An ``AreaEventMapping`` writes the rest of the event around the body, and reads it back checked before it asks the
/// codec for the body: the kind the codec gives for the post's persistence, the `d` tag of a replaceable post, the
/// scope's cells (`g`), the topics (`t`), the labels (`L` and `l`) and the expiry (`expiration`). Those tags are the
/// mapping's alone, so a codec never writes them.
///
/// Pure value code: a codec doesn't log. The service that calls it logs what comes of each event, by counts and codes.
public protocol AreaEventCodec: Sendable {
    /// The feed's own content.
    associatedtype Body: Sendable & Hashable

    /// The kinds of the events the codec reads: every kind ``kind(for:)`` gives, and any older kind it still reads.
    var kinds: Set<Event.Kind> { get }

    /// The kind of the event for a post kept as `persistence`: an ephemeral kind (20000–29999) for an ephemeral post,
    /// a regular kind for a stored one, and an addressable kind (30000–39999) for a replaceable one.
    ///
    /// - Throws: ``AreaPostError/unsupported`` when the feed keeps no posts that way.
    func kind(for persistence: AreaPost<Body>.Persistence) throws(AreaPostError) -> Event.Kind

    /// `body` as an event's content and the tags of its own, never named `d`, `g`, `t`, `L`, `l` or `expiration`.
    ///
    /// - Throws: An ``AreaPostError`` that says why the body can't be written, such as
    ///   ``AreaPostError/invalid(field:)`` or ``AreaPostError/tooLarge``.
    func encode(_ body: Body) throws(AreaPostError) -> (content: String, tags: [Event.Tag])

    /// The body `event` carries, checked as the codec checks its own fields; nil when the event isn't one of the
    /// feed's or is malformed. Its signature, kind, address and cells are checked already. Its expiry is read but not
    /// checked, since only the reader knows the time to check it at.
    func decode(_ event: Event) -> Body?
}
