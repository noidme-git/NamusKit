import Foundation

/// Labels about events, people, addresses, relays or topics (NIP-32, kind 1985), such as the ones moderators publish:
/// each label a value in a namespace.
///
/// A namespace says whose vocabulary a label is in, so an app reads only the namespaces it knows; which ones it reads,
/// such as its moderators', is the app's configuration. The event declares each namespace in an `L` tag and carries
/// each label in an `l` tag that marks its namespace, `["l", value, namespace]`, then names what it labels in `e`,
/// `p`, `a`, `r` and `t` tags. Read as NIP-32 says:
///
/// - With no `L` tag, a label keeps the namespace its mark names, and a label with no mark is in "ugc", content its
///   users wrote.
/// - With `L` tags, a label whose mark names no namespace they declare, or that has no mark, is dropped.
///
/// The same rules read the labels an event carries about itself: see ``Event/selfLabels``.
///
/// ```swift
/// let labels = LabelEvent(labels: [.init(namespace: "moderation", value: "removed")], targets: [.address(listing)])
/// let event = try labels.unsigned(author: moderator.publicKey, createdAt: .now).signed(with: moderator)
/// ```
///
/// Anyone can publish labels about anything: take them only from keys the app trusts, such as its moderators'.
public struct LabelEvent: Sendable, Hashable {
    /// A label: a value in a namespace.
    public struct Label: Sendable, Hashable {
        /// The vocabulary the value is in, such as "moderation", or "ugc" for content a user wrote.
        public var namespace: String

        /// The label itself, such as "removed".
        public var value: String

        /// A label of `value` in `namespace`.
        public init(namespace: String, value: String) {
            self.namespace = namespace
            self.value = value
        }
    }

    /// Something labelled.
    public enum Target: Sendable, Hashable {
        /// An event, by its ID: an `e` tag.
        case event(Event.ID)

        /// A person, by their key: a `p` tag.
        case person(PublicKey)

        /// Whichever version of a replaceable or addressable event is at an address: an `a` tag.
        case address(Event.Address)

        /// A relay, by its URL, a `ws` or `wss` URL with a host: an `r` tag. An `r` tag that holds any other URL, or a
        /// word, isn't read as a relay.
        case relay(URL)

        /// A topic, a hashtag's word: a `t` tag.
        case topic(String)
    }

    /// The labels, in order.
    public var labels: [Label]

    /// What the labels are about, in order.
    public var targets: [Target]

    /// Words about the labels, the event's content; empty when there are none.
    public var comment: String

    /// Tags of the caller's own, such as an expiration (NIP-40), written after the targets and kept in order.
    ///
    /// An `e`, `p`, `a`, `r` or `t` tag that names something of its kind is a target: one passed here reads back
    /// among the ``targets``, so pass those there.
    public var tags: [Event.Tag]

    /// Creates labels about `targets`.
    ///
    /// - Parameters:
    ///   - labels: The labels.
    ///   - targets: What they're about.
    ///   - comment: Words about them; none by default.
    ///   - tags: Tags of the caller's own, written after the targets; none by default.
    public init(labels: [Label], targets: [Target], comment: String = "", tags: [Event.Tag] = []) {
        self.labels = labels
        self.targets = targets
        self.comment = comment
        self.tags = tags
    }

    /// Reads a label event: its labels, by the rules above, what it labels, and every other tag, in ``tags``.
    ///
    /// An `e`, `p`, `a`, `r` or `t` tag that names nothing of its kind, such as an `e` tag without an ID or an `r` tag
    /// that isn't a relay's `ws` or `wss` URL, isn't a target, and stays among the ``tags``.
    ///
    /// - Throws: ``NostrError/unexpectedKind(_:)`` for an event that isn't a label event, and
    ///   ``NostrError/malformedEvent`` for one that labels nothing.
    public init(parsing event: Event) throws(NostrError) {
        guard event.kind == .label else { throw .unexpectedKind(event.kind) }
        labels = Self.labels(in: event.tags)
        var targets: [Target] = []
        var tags: [Event.Tag] = []
        for tag in event.tags where tag.name != "L" && tag.name != "l" {
            if let target = Target(tag) {
                targets.append(target)
            } else {
                tags.append(tag)
            }
        }
        guard !targets.isEmpty else { throw .malformedEvent }
        self.targets = targets
        self.tags = tags
        comment = event.content
    }

    /// The labels as `author` publishes them: a kind-1985 event that declares each namespace once, in the order the
    /// labels first use them, then carries the labels, then the targets, then ``tags``, with the comment as its
    /// content.
    ///
    /// - Parameters:
    ///   - author: The key that labels, such as a moderator's.
    ///   - createdAt: When it labels them.
    public func unsigned(author: PublicKey, createdAt: Date) -> UnsignedEvent {
        UnsignedEvent(
            author: author,
            kind: .label,
            tags: Self.tags(for: labels) + targets.map(\.tag) + tags,
            content: comment,
            createdAt: createdAt
        )
    }

    /// The labels `tags` carry, by NIP-32's rules: the one reading of `L` and `l` tags, for label events and the
    /// labels an event carries about itself.
    static func labels(in tags: [Event.Tag]) -> [Label] {
        let declared = Set(tags.lazy.filter { $0.name == "L" }.compactMap(\.value))
        return tags.compactMap { tag in
            guard tag.name == "l", let value = tag.value else { return nil }
            let mark = tag.values.count > 1 ? tag.values[1] : nil
            if declared.isEmpty { return Label(namespace: mark ?? "ugc", value: value) }
            guard let mark, declared.contains(mark) else { return nil }
            return Label(namespace: mark, value: value)
        }
    }

    /// `labels` as tags: each namespace declared once, in the order the labels first use it, then each label.
    static func tags(for labels: [Label]) -> [Event.Tag] {
        var seen: Set<String> = []
        let namespaces = labels.map(\.namespace).filter { seen.insert($0).inserted }
        return namespaces.map { Event.Tag.labelNamespace($0) } + labels.map { Event.Tag.label($0) }
    }
}

extension LabelEvent.Target {
    /// The target a tag names; nil for a tag of another name, or one that names nothing of its kind.
    fileprivate init?(_ tag: Event.Tag) {
        guard let value = tag.value else { return nil }
        let target: Self? = switch tag.name {
        case "e": (try? Event.ID(hexEncoded: value)).map(Self.event)
        case "p": (try? PublicKey(hexEncoded: value)).map(Self.person)
        case "a": Event.Address(tagValue: value).map(Self.address)
        case "r": URL(string: value).flatMap { $0.isRelayURL ? Self.relay($0) : nil }
        case "t": value.isEmpty ? nil : .topic(value)
        default: nil
        }
        guard let target else { return nil }
        self = target
    }

    /// The tag that names the target.
    fileprivate var tag: Event.Tag {
        switch self {
        case .event(let id): .event(id)
        case .person(let key): .publicKey(key)
        case .address(let address): .address(address)
        case .relay(let url): Event.Tag("r", [url.absoluteString])
        case .topic(let topic): Event.Tag("t", [topic])
        }
    }
}
