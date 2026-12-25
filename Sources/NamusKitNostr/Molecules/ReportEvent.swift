import Foundation

/// A report of a person, or of something they published, to whoever moderates it (NIP-56, kind 1984): what it's
/// about, in which of NIP-56's categories, and the reporter's words.
///
/// A report is sent as an event anyone can read, signed by the reporter, or as a rumor inside a gift wrap to a
/// moderator alone (NIP-59), which ``init(parsing:)-(UnsignedEvent)`` reads. Every report names the person it's about
/// in a `p` tag, and the thing reported in the tag NIP-56 gives it, with the category as that tag's third field:
///
/// - a person: `["p", key, category]`;
/// - an event: `["e", id, category]`, then `["p", author]`;
/// - an address: `["a", address, category]`, then `["p", author]`;
/// - a blob: `["x", sha256, category]`, then what holds it when that's known, `["e", id, category]` for an event or
///   `["a", address, category]` for an address, then `["server", url]` when that's known, then `["p", author]`.
///   NIP-56 names a blob's holder by its event; an address names a blob in whichever version of a replaceable or
///   addressable event is current, such as a listing's photo.
///
/// Any other tags, an adapter's own such as labels (NIP-32) that qualify the report, follow those, in order, and a
/// report read back keeps them in ``tags``.
///
/// ```swift
/// let report = ReportEvent(target: .event(note.id, author: note.author), category: .spam, comment: "Ads")
/// let event = try report.unsigned(author: key.publicKey, createdAt: .now).signed(with: key)
/// ```
public struct ReportEvent: Sendable, Hashable {
    /// Why something is reported: NIP-56's types.
    public enum Category: String, Sendable, Hashable, CaseIterable {
        /// Depictions of nudity, porn and the like.
        case nudity
        /// Software meant to harm, such as a virus or a scam.
        case malware
        /// Profanity, hateful speech and the like.
        case profanity
        /// Something that may be illegal where the reporter or the moderator is.
        case illegal
        /// Spam.
        case spam
        /// Someone pretending to be someone else; it fits reports of a person.
        case impersonation
        /// Anything else, and every type NIP-56 doesn't name, as a report read from another client may carry.
        case other
    }

    /// What a report is about.
    public enum Target: Sendable, Hashable {
        /// A person, by their key.
        case person(PublicKey)

        /// An event, by its ID, and its author.
        case event(Event.ID, author: PublicKey)

        /// Whichever version of a replaceable or addressable event is at an address, such as a listing; the address
        /// names its author, the person reported.
        case address(Event.Address)

        /// A blob, such as a photo, by its SHA-256 in 64 lowercase hex digits: with what holds it and the server it's
        /// kept on, when the reporter knows them, and the person who published it.
        case blob(sha256: String, holder: Holder?, server: URL?, author: PublicKey)

        /// The person reported: the key the report's `p` tag names.
        public var person: PublicKey {
            switch self {
            case .person(let key), .event(_, let key), .blob(_, _, _, let key): key
            case .address(let address): address.author
            }
        }
    }

    /// What holds a reported blob.
    public enum Holder: Sendable, Hashable {
        /// The event the blob is in, by its ID.
        case event(Event.ID)

        /// Whichever version of a replaceable or addressable event is at an address, such as a listing whose photo
        /// is reported.
        case address(Event.Address)
    }

    /// What the report is about.
    public var target: Target

    /// Why it's reported.
    public var category: Category

    /// The reporter's words, the event's content; empty when they gave none.
    public var comment: String

    /// Tags of the caller's own, written after the target's and kept in order: everything a report read back holds
    /// besides its target.
    ///
    /// A report's first `p` tag and its `x`, `a`, `e` and `server` tags are read as its target, as
    /// ``init(parsing:)-(UnsignedEvent)`` says: an `x`, `a`, `e` or `server` tag passed here can read back as the
    /// target, or part of it, or leave the report unreadable, so name the target only through ``target``.
    public var tags: [Event.Tag]

    /// Creates a report.
    ///
    /// - Parameters:
    ///   - target: What it's about.
    ///   - category: Why it's reported.
    ///   - comment: The reporter's words; none by default.
    ///   - tags: Tags of the caller's own, written after the target's; none by default.
    public init(target: Target, category: Category, comment: String = "", tags: [Event.Tag] = []) {
        self.target = target
        self.category = category
        self.comment = comment
        self.tags = tags
    }

    /// Reads a report anyone can read, signed by the reporter.
    ///
    /// - Throws: As ``init(parsing:)-(UnsignedEvent)`` does.
    public init(parsing event: Event) throws(NostrError) {
        try self.init(parsing: event.unsignedEvent)
    }

    /// Reads a report, such as the rumor of a gift wrap, from its tags and content.
    ///
    /// The thing reported is the first of an `x` tag (a blob, held by the first `e` tag's event, or else the first `a`
    /// tag's address, and kept on the first `server` tag's server), an `a` tag (an address) and an `e` tag (an event);
    /// with none of them, the report is about the person in its first `p` tag. The category is the third field of the
    /// target's tag, or else of the `p` tag; a word NIP-56 doesn't name, or none, reads as ``Category/other``. Every
    /// tag besides those goes to ``tags``.
    ///
    /// - Throws: ``NostrError/unexpectedKind(_:)`` for an event that isn't a report;
    ///   ``NostrError/malformedEvent`` for a report with no `p` tag, an address of someone other than its `p` tag's
    ///   person, or a blob's hash or an address that isn't one; ``NostrError/invalidKey`` and
    ///   ``NostrError/invalidEventID`` for a key or ID that isn't one.
    public init(parsing rumor: UnsignedEvent) throws(NostrError) {
        guard rumor.kind == .report else { throw .unexpectedKind(rumor.kind) }
        var reading = TagReading(rumor.tags)
        guard let personTag = reading.take("p"), let personValue = personTag.value else { throw .malformedEvent }
        let person = try PublicKey(hexEncoded: personValue)
        let targetTag: Event.Tag?
        if let hashTag = reading.take("x") {
            guard let hash = hashTag.value, LowercaseHex.decode(hash, byteCount: 32) != nil else {
                throw .malformedEvent
            }
            let holder = try Self.holder(in: &reading)
            let server = reading.take("server") { $0.value.flatMap(URL.init(string:)) != nil }?.value
            target = .blob(sha256: hash, holder: holder, server: server.flatMap(URL.init(string:)), author: person)
            targetTag = hashTag
        } else if let addressTag = reading.take("a") {
            let address = try Self.address(in: addressTag)
            guard address.author == person else { throw .malformedEvent }
            target = .address(address)
            targetTag = addressTag
        } else if let eventTag = reading.take("e") {
            target = .event(try Self.eventID(in: eventTag), author: person)
            targetTag = eventTag
        } else {
            target = .person(person)
            targetTag = nil
        }
        let word = Self.category(in: targetTag) ?? Self.category(in: personTag)
        category = word.flatMap(Category.init(rawValue:)) ?? .other
        comment = rumor.content
        tags = reading.rest
    }

    /// The report as `author` sends it: a kind-1984 event with the target's tags, then ``tags``, and the comment as
    /// its content. Sign it to publish it, or wrap it as a rumor for a moderator alone.
    ///
    /// - Parameters:
    ///   - author: The reporter's key.
    ///   - createdAt: When the report is made.
    public func unsigned(author: PublicKey, createdAt: Date) -> UnsignedEvent {
        UnsignedEvent(author: author, kind: .report, tags: targetTags + tags, content: comment, createdAt: createdAt)
    }

    /// The target's tags, in the order ``unsigned(author:createdAt:)`` writes them.
    private var targetTags: [Event.Tag] {
        let word = category.rawValue
        let author = Event.Tag.publicKey(target.person)
        switch target {
        case .person(let key):
            return [Event.Tag("p", [key.hexEncodedString(), word])]
        case .event(let id, _):
            return [Event.Tag("e", [id.hexEncodedString(), word]), author]
        case .address(let address):
            return [Event.Tag("a", [address.tagValue, word]), author]
        case .blob(let hash, let holder, let server, _):
            return [Event.Tag("x", [hash, word])]
                + (holder.map { [$0.tag(category: word)] } ?? [])
                + (server.map { [Event.Tag("server", [$0.absoluteString])] } ?? [])
                + [author]
        }
    }

    /// What holds a blob: the first `e` tag's event, or else the first `a` tag's address; nil with neither.
    private static func holder(in reading: inout TagReading) throws(NostrError) -> Holder? {
        if let eventTag = reading.take("e") {
            return .event(try eventID(in: eventTag))
        }
        guard let addressTag = reading.take("a") else { return nil }
        return .address(try address(in: addressTag))
    }

    /// The address an `a` tag names.
    private static func address(in tag: Event.Tag) throws(NostrError) -> Event.Address {
        guard let address = tag.value.flatMap(Event.Address.init(tagValue:)) else { throw .malformedEvent }
        return address
    }

    /// The ID an `e` tag names.
    private static func eventID(in tag: Event.Tag) throws(NostrError) -> Event.ID {
        guard let value = tag.value else { throw .malformedEvent }
        return try Event.ID(hexEncoded: value)
    }

    /// The category word a target's tag carries, its third field.
    private static func category(in tag: Event.Tag?) -> String? {
        guard let tag, tag.values.count > 1 else { return nil }
        return tag.values[1]
    }
}

extension ReportEvent.Holder {
    /// The holder's tag in a report under `category`: `["e", id, category]` or `["a", address, category]`.
    fileprivate func tag(category: String) -> Event.Tag {
        switch self {
        case .event(let id): Event.Tag("e", [id.hexEncodedString(), category])
        case .address(let address): Event.Tag("a", [address.tagValue, category])
        }
    }
}

/// A codec's reading of an event's tags: it takes the tags it reads, the first of each name, and what's left, in order,
/// is the rest.
struct TagReading {
    private var remaining: [Event.Tag?]

    /// A reading of `tags`, none taken yet.
    init(_ tags: [Event.Tag]) {
        remaining = tags
    }

    /// Takes the first tag not yet taken that's named `name` and meets `condition`, if there is one.
    mutating func take(_ name: String, where condition: (Event.Tag) -> Bool = { _ in true }) -> Event.Tag? {
        guard let index = remaining.firstIndex(where: { $0.map { $0.name == name && condition($0) } == true }) else {
            return nil
        }
        defer { remaining[index] = nil }
        return remaining[index]
    }

    /// The tags not taken, in order.
    var rest: [Event.Tag] {
        remaining.compactMap { $0 }
    }
}
