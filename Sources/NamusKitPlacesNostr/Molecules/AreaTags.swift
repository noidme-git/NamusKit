import NamusKitNostr
import NamusKitPlaces

/// The tags an area post's event carries for its place and what it's about, the same for every feed: the one owner of
/// their names, which the event's tags and the filters that read them both use.
enum AreaTags {
    /// A cell of the scope's chain: `["g", cell]`, one for each, coarsest first.
    static let cell: Filter.TagName = "g"
    /// A topic: `["t", topic]`.
    static let topic: Filter.TagName = "t"
    /// The labels' namespace (NIP-32): `["L", namespace]`.
    static let labelNamespace: Filter.TagName = "L"
    /// A label (NIP-32): `["l", label, namespace]`.
    static let label: Filter.TagName = "l"
    /// A replaceable post's key, which with the kind and author makes its address: `["d", key]`.
    static let key: Filter.TagName = "d"
    /// The expiry (NIP-40): `["expiration", seconds]`.
    static let expiration = "expiration"

    /// The names of the tags only the mapping writes, which a codec's own tags never take.
    static let reserved: Set<String> = [
        cell.text, topic.text, labelNamespace.text, label.text, key.text, expiration
    ]

    /// The tags for a post filed under `scope`, about `topics`, with `labels` under `namespace`: a `g` for each cell,
    /// coarsest first, a `t` for each topic, and when there are labels, the namespace's `L` and an `l` for each, the
    /// topics and labels in order.
    static func tags(scope: AreaScope, topics: Set<String>, labels: Set<String>, namespace: String) -> [Event.Tag] {
        var tags = scope.cells.map { Event.Tag(cell.text, [$0.rawValue]) }
        tags += topics.sorted().map { Event.Tag(topic.text, [$0]) }
        if !labels.isEmpty {
            tags.append(Event.Tag(labelNamespace.text, [namespace]))
            tags += labels.sorted().map { Event.Tag(label.text, [$0, namespace]) }
        }
        return tags
    }
}

extension Filter.TagName {
    /// The name as a tag writes it.
    var text: String {
        String(letter)
    }
}
