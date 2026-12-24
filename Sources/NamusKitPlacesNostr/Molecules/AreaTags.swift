import Foundation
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

    /// The scope the `g` tags among `tags` give; nil unless each names a cell, written in lower case as relays match
    /// it, and together they're a chain whose finest cell is no longer than `maximumLength`
    /// (``AreaScope/init(cells:maximumLength:)``).
    static func scope(in tags: [Event.Tag], maximumLength: Int) -> AreaScope? {
        var cells: [Geohash] = []
        for tag in tags where tag.name == cell.text {
            guard let text = tag.value, let geohash = Geohash(rawValue: text), geohash.rawValue == text else {
                return nil
            }
            cells.append(geohash)
        }
        return AreaScope(cells: cells, maximumLength: maximumLength)
    }

    /// The topics the `t` tags among `tags` give.
    static func topics(in tags: [Event.Tag]) -> Set<String> {
        Set(tags.filter { $0.name == topic.text }.compactMap(\.value))
    }

    /// The labels the `l` tags among `tags` give under `namespace`: those that name it after the label. A label in
    /// another namespace, or none, isn't the feed's.
    static func labels(in tags: [Event.Tag], namespace: String) -> Set<String> {
        Set(tags.filter { $0.name == label.text && $0.values.count >= 2 && $0.values[1] == namespace }
            .map(\.values[0]))
    }

    /// The expiry the first `expiration` tag among `tags` gives (NIP-40): a time in whole seconds since 1970, in
    /// decimal digits alone; nil when there's none, and when its value is anything else, as NIP-40 has a client read
    /// it.
    static func expirationDate(in tags: [Event.Tag]) -> Date? {
        guard let text = tags.first(where: { $0.name == expiration })?.value,
              !text.isEmpty, text.allSatisfy({ $0.isASCII && $0.isWholeNumber }),
              let seconds = Int(text) else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(seconds))
    }
}

extension Filter.TagName {
    /// The name as a tag writes it.
    var text: String {
        String(letter)
    }
}
