import Foundation
import NamusKitWire

/// A list a person keeps (NIP-51), such as the people and words they mute or the things they bookmarked: items anyone
/// may read, in the event's tags, and items only they may, sealed to their own key in its content.
///
/// Every item is a tag: a person a `p` tag, an event such as a note an `e` tag, an addressable event such as a listing
/// an `a` tag, a topic a `t` tag and a word a `word` tag, each as an ``Item``. Any other tag is kept as it is, as
/// ``Item/other(_:)``, so a list another client wrote loses nothing when it's read and written again. The private
/// items are written as a JSON array of tags and sealed with NIP-44 version 2 from the owner's key to itself, through
/// the ``NostrSigner`` that signs the list, so only that key opens them. What they hold is bound by what the signer
/// seals: 65,535 bytes of JSON by default, close to 900 people.
///
/// Lists are replaceable: relays keep each person's newest of each kind, such as their ``Event/Kind/muteList`` and
/// their ``Event/Kind/bookmarks``, so the newest wins. A set, of a kind from 30000 to 39999, is one of several of its
/// kind, told apart by its ``identifier``: its `d` tag.
///
/// ```swift
/// let muted = ListEvent(kind: .muteList, publicItems: [.word("spoiler")], privateItems: [.person(stranger)])
/// let event = try await muted.unsigned(sealedBy: signer, createdAt: .now).signed(by: signer)
/// let opened = try await ListEvent(opening: event, with: signer)
/// ```
///
/// A list is opened only as its owner's: another key's list is refused, even one whose sealed part that key sealed
/// for this one, and so is a list whose sealed part was changed or isn't a JSON array of tags. Private items another
/// client sealed with the older NIP-04 aren't opened: they're kept, as ``unreadablePrivateContent``, and a list that
/// holds them is written again only when its caller says to discard them, so they're never lost unnoticed.
///
/// What anyone may read of a list is read without opening it, with ``init(unopened:)``: its owner's when their
/// signer can't open it now, such as one out of reach or one that says no, and another person's. Its sealed part is
/// kept unopened in the same way.
public struct ListEvent: Sendable, Hashable {
    /// One item of a list: a tag, read as what it names.
    ///
    /// A tag is one of the named items only when it's exactly that item's tag: its name and one value that names
    /// something of its kind, written as this kit writes it. Any other is ``other(_:)``, such as a `p` tag with a
    /// relay hint, so every item is written back as the tag it was read from. A `p` or `e` tag with more after its key
    /// or ID still names that person or event: ``person`` and ``eventID`` read whom and what any item names.
    public enum Item: Sendable, Hashable {
        /// A person, by their key: `["p", <key in hex>]`.
        case person(PublicKey)

        /// An event, such as a note or a thread, by its ID: `["e", <ID in hex>]`.
        case event(Event.ID)

        /// Whichever version of a replaceable or addressable event is at an address, such as a listing:
        /// `["a", <kind>:<author>:<d>]`.
        case address(Event.Address)

        /// A topic, a hashtag's word: `["t", <topic>]`, not empty.
        case topic(String)

        /// A word or words, such as one a mute list hides text by: `["word", <word>]`, not empty.
        case word(String)

        /// Any other tag, kept as it is. A tag that is exactly one of the named items' reads back as that item.
        case other(Event.Tag)

        /// The item `tag` is: a named item when `tag` is exactly its tag, and ``other(_:)`` otherwise.
        public init(_ tag: Event.Tag) {
            if let named = Self.named(by: tag), named.tag == tag {
                self = named
            } else {
                self = .other(tag)
            }
        }

        /// The person the item names: a ``person(_:)``'s key, and the key of a `p` tag with more after it, such as a
        /// relay hint and a petname (NIP-01), which is kept as ``other(_:)``; nil for any other item.
        public var person: PublicKey? {
            guard case .person(let key) = Self.named(by: tag) else { return nil }
            return key
        }

        /// The event the item names: an ``event(_:)``'s ID, and the ID of an `e` tag with more after it, such as a
        /// relay hint and a marker (NIP-01, NIP-10), which is kept as ``other(_:)``; nil for any other item.
        public var eventID: Event.ID? {
            guard case .event(let id) = Self.named(by: tag) else { return nil }
            return id
        }

        /// The tag the item is written as.
        public var tag: Event.Tag {
            switch self {
            case .person(let key): .publicKey(key)
            case .event(let id): .event(id)
            case .address(let address): .address(address)
            case .topic(let topic): Event.Tag("t", [topic])
            case .word(let word): Event.Tag("word", [word])
            case .other(let tag): tag
            }
        }

        /// The named item a tag's name and first value give, if any, whatever else the tag holds.
        private static func named(by tag: Event.Tag) -> Self? {
            guard let value = tag.value else { return nil }
            return switch tag.name {
            case "p": (try? PublicKey(hexEncoded: value)).map(Self.person)
            case "e": (try? Event.ID(hexEncoded: value)).map(Self.event)
            case "a": Event.Address(tagValue: value).map(Self.address)
            case "t": value.isEmpty ? nil : .topic(value)
            case "word": value.isEmpty ? nil : .word(value)
            default: nil
            }
        }
    }

    /// The list's kind, such as ``Event/Kind/muteList`` or ``Event/Kind/bookmarks``, or a set's, from 30000 to 39999.
    public var kind: Event.Kind

    /// A set's identifier, its `d` tag, which tells it apart from its author's other sets of its kind; nil for a list
    /// without one.
    public var identifier: String?

    /// The items anyone may read, in order: the event's tags, after its `d` tag.
    public var publicItems: [Item]

    /// The items only the owner may read, in order: sealed to their own key in the event's content.
    public var privateItems: [Item]

    /// Private items the list holds only as they were sealed, unopened: those another client sealed in a form this kit
    /// doesn't open, such as NIP-04's, and any of a list read with ``init(unopened:)``. They're kept as they are, so
    /// writing the list doesn't replace them unnoticed; nil when there are none.
    public private(set) var unreadablePrivateContent: String?

    /// Creates a list.
    ///
    /// - Parameters:
    ///   - kind: The list's kind.
    ///   - identifier: A set's identifier, its `d` tag; none by default, as a list that isn't a set has.
    ///   - publicItems: The items anyone may read; none by default.
    ///   - privateItems: The items only the owner may read; none by default.
    public init(kind: Event.Kind, identifier: String? = nil, publicItems: [Item] = [], privateItems: [Item] = []) {
        self.kind = kind
        self.identifier = identifier
        self.publicItems = publicItems
        self.privateItems = privateItems
    }

    /// Reads `event` as a list without opening its private items: what anyone may read of it, whoever wrote it, with
    /// no signer.
    ///
    /// Its first `d` tag, when that holds one value, is its ``identifier``, and its other tags its public items. Its
    /// content, when it has any, isn't opened: it's kept as ``unreadablePrivateContent``, with no private items, so
    /// the list is written again only when its caller says to discard them. Read a list this way when its owner's
    /// signer can't open it now, such as one out of reach or one that says no, and to read another person's list.
    ///
    /// - Parameter event: A list event.
    public init(unopened event: Event) {
        kind = event.kind
        var tags = event.tags
        if let index = tags.firstIndex(where: { $0.name == "d" }), tags[index].values.count == 1 {
            identifier = tags.remove(at: index).values[0]
        }
        publicItems = tags.map(Item.init)
        privateItems = []
        unreadablePrivateContent = event.content.isEmpty ? nil : event.content
    }

    /// Reads `event` as the list of the signer's key, opening its private items with that key.
    ///
    /// Its identifier and public items are read as ``init(unopened:)`` reads them. Content sealed with NIP-04 isn't
    /// opened: it's kept as ``unreadablePrivateContent``, with no private items.
    ///
    /// - Parameters:
    ///   - event: A list event, signed by its author.
    ///   - owner: The key whose list it must be.
    /// - Throws: ``SignerError/malformed(_:)`` with ``NostrError/authorMismatch`` when another key wrote the list,
    ///   with ``NostrError/authenticationFailed`` when its sealed part was changed or wasn't sealed by this key for
    ///   itself, with ``NostrError/malformedEvent`` when what it opens to isn't a JSON array of tags, each with a
    ///   name, and with another ``NostrError`` when the sealed part isn't a NIP-44 version 2 payload; and what the
    ///   signer throws when it can't or won't open it.
    public init(opening event: Event, with owner: some NostrSigner) async throws(SignerError) {
        guard event.author == owner.publicKey else { throw .malformed(.authorMismatch) }
        self.init(unopened: event)
        guard let sealed = unreadablePrivateContent, !Self.isSealedWithNIP04(sealed) else { return }
        let text = try await owner.open(sealed, from: owner.publicKey)
        do {
            privateItems = try JSONDecoder().decode([Event.Tag].self, from: Data(text.utf8)).map(Item.init)
        } catch {
            throw .malformed(.malformedEvent)
        }
        unreadablePrivateContent = nil
    }

    /// The list as an event for `owner` to sign: its ``identifier`` as its first tag, its public items as the tags
    /// after it, and its private items sealed to `owner`'s own key as the content, which is empty when there are none.
    ///
    /// - Parameters:
    ///   - owner: The key whose list it is, which seals its private items and signs the event.
    ///   - createdAt: The event's date: make it later than the list it replaces, so relays keep this one.
    ///   - discardingUnreadable: Whether to replace the private items it holds unopened, its
    ///     ``unreadablePrivateContent``, with its own private items; false by default, so they're never lost
    ///     unnoticed. Pass true only once the person knows those items go.
    /// - Throws: ``SignerError/malformed(_:)`` with ``NostrError/unreadableListContent`` when the list holds private
    ///   items unopened and `discardingUnreadable` is false, and with ``NostrError/invalidPlaintextLength`` when its
    ///   private items are too long to seal; and what the signer throws when it can't or won't seal them.
    public func unsigned(
        sealedBy owner: some NostrSigner,
        createdAt: Date,
        discardingUnreadable: Bool = false
    ) async throws(SignerError) -> UnsignedEvent {
        guard unreadablePrivateContent == nil || discardingUnreadable else {
            throw .malformed(.unreadableListContent)
        }
        var content = ""
        if !privateItems.isEmpty {
            let items = JSONValue.array(privateItems.map { .array($0.tag.fields.map(JSONValue.string)) })
            content = try await owner.seal(JSONValue.canonicalText(items), for: owner.publicKey)
        }
        let tags = (identifier.map { [Event.Tag.identifier($0)] } ?? []) + publicItems.map(\.tag)
        return UnsignedEvent(author: owner.publicKey, kind: kind, tags: tags, content: content, createdAt: createdAt)
    }

    /// Whether `content` is sealed with NIP-04, as `<base64>?iv=<base64>`: a NIP-44 payload is base64 alone.
    private static func isSealedWithNIP04(_ content: String) -> Bool {
        content.contains("?iv=")
    }
}
