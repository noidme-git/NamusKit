import Foundation
import NamusKitWire

/// Which events a subscription asks a relay for (NIP-01).
///
/// Every condition that's set must hold for an event to match. A condition left `nil` matches anything; an empty set
/// matches nothing, as relays read it, so `Filter(authors: [])` asks for no events at all. A subscription with
/// several filters gets the events that match any of them.
///
/// ```swift
/// // Private messages for `me` from the last week.
/// let lastWeek = Date.now.addingTimeInterval(-604_800)
/// let filter = Filter(kinds: [.giftWrap], tags: ["p": [me.hexEncodedString()]], since: lastWeek)
/// ```
///
/// Relays aren't trusted to apply filters: a ``Relay`` passes on only the events that match. A ``search`` is the one
/// condition left to the relay, which alone knows how it reads one.
public struct Filter: Sendable, Hashable {
    /// The IDs an event must have one of, or `nil` for any.
    public var ids: Set<Event.ID>?

    /// The authors an event must have one of, or `nil` for any.
    public var authors: Set<PublicKey>?

    /// The kinds an event must be one of, or `nil` for any.
    public var kinds: Set<Event.Kind>?

    /// For each tag name, the values one of the event's tags of that name must have as its first value, such as
    /// `["p": [key]]` for events that tag `key`. A name with an empty set of values matches nothing.
    public var tags: [TagName: Set<String>]

    /// The earliest date an event may have, or `nil` for no limit.
    public var since: Date?

    /// The latest date an event may have, or `nil` for no limit.
    public var until: Date?

    /// How many stored events the relay should send at most, newest first, before it signals the end of its stored
    /// events, or `nil` for the relay's own limit. Events that come later aren't limited.
    public var limit: Int?

    /// Words to search for (NIP-50), such as `"bicycle red"`, read as the relay reads them: by default, events whose
    /// content holds them; or `nil` for no search.
    ///
    /// Only a relay that lists NIP-50 in its information searches: one that doesn't ignores the field, and sends every
    /// event the rest of the filter matches. So a ``RelayPool`` sends a filter with a search only to the relays that
    /// list NIP-50, and the other filters of the request to the rest too. How a relay matches the words is its own, so
    /// ``matches(_:)`` leaves this condition to it. It sends what it finds best first, by its own ranking, and keeps to
    /// the filter's `limit` in that order rather than by date, so a search can't be read on by date: a fetch with one
    /// reads one page of the best matches, and its other filters only to that page, so fetch a search apart from
    /// filters that don't search; reading further is the relay's own, such as with words of its own in the search. The
    /// words are what a person typed: never log them.
    public var search: String?

    /// Creates a filter.
    ///
    /// - Parameters:
    ///   - ids: The IDs an event must have one of; any by default.
    ///   - authors: The authors an event must have one of; any by default.
    ///   - kinds: The kinds an event must be one of; any by default.
    ///   - tags: For each tag name, the values one of the event's tags must have; none by default.
    ///   - since: The earliest date; none by default.
    ///   - until: The latest date; none by default.
    ///   - limit: How many stored events the relay should send at most; the relay's limit by default.
    ///   - search: Words to search for, at relays that search (NIP-50); none by default.
    public init(
        ids: Set<Event.ID>? = nil,
        authors: Set<PublicKey>? = nil,
        kinds: Set<Event.Kind>? = nil,
        tags: [TagName: Set<String>] = [:],
        since: Date? = nil,
        until: Date? = nil,
        limit: Int? = nil,
        search: String? = nil
    ) {
        self.ids = ids
        self.authors = authors
        self.kinds = kinds
        self.tags = tags
        self.since = since
        self.until = until
        self.limit = limit
        self.search = search
    }

    /// Whether `event` meets every condition of the filter but its ``search``, which is the relay's to apply. The
    /// ``limit`` isn't a condition, so it's not checked.
    public func matches(_ event: Event) -> Bool {
        if let ids, !ids.contains(event.id) { return false }
        if let authors, !authors.contains(event.author) { return false }
        if let kinds, !kinds.contains(event.kind) { return false }
        let timestamp = event.unsignedEvent.timestamp
        if let since, timestamp < UnsignedEvent.timestamp(of: since) { return false }
        if let until, timestamp > UnsignedEvent.timestamp(of: until) { return false }
        for (name, values) in tags {
            let letter = String(name.letter)
            let tagged = event.tags.contains { tag in
                tag.name == letter && tag.value.map(values.contains) == true
            }
            guard tagged else { return false }
        }
        return true
    }
}

extension Filter {
    /// The filter as the JSON object a `REQ` message carries, its lists sorted.
    var json: JSONValue {
        var object: [String: JSONValue] = [:]
        if let ids {
            object["ids"] = .array(ids.map { $0.hexEncodedString() }.sorted().map(JSONValue.string))
        }
        if let authors {
            object["authors"] = .array(authors.map { $0.hexEncodedString() }.sorted().map(JSONValue.string))
        }
        if let kinds {
            object["kinds"] = .array(kinds.sorted().map { .number(Double($0.rawValue)) })
        }
        for (name, values) in tags {
            object["#\(name.letter)"] = .array(values.sorted().map(JSONValue.string))
        }
        if let since {
            object["since"] = .number(Double(UnsignedEvent.timestamp(of: since)))
        }
        if let until {
            object["until"] = .number(Double(UnsignedEvent.timestamp(of: until)))
        }
        if let limit {
            object["limit"] = .number(Double(max(0, min(limit, JSONValue.largestExactInteger))))
        }
        if let search {
            object["search"] = .string(search)
        }
        return .object(object)
    }

    /// Reads a filter from the JSON object a `REQ` message carries. Fields this kit doesn't know are ignored.
    init(json: JSONValue) throws(NostrError) {
        guard case .object(let object) = json else { throw .malformedFilter }
        self.init()
        for (key, value) in object {
            try read(value, forKey: key)
        }
    }

    /// Sets the condition `key` names from its JSON value.
    private mutating func read(_ value: JSONValue, forKey key: String) throws(NostrError) {
        switch key {
        case "ids":
            ids = try Self.set(value) { text throws(NostrError) in try Event.ID(hexEncoded: text) }
        case "authors":
            authors = try Self.set(value) { text throws(NostrError) in try PublicKey(hexEncoded: text) }
        case "kinds":
            guard case .array(let numbers) = value else { throw .malformedFilter }
            kinds = Set(try numbers.map { number throws(NostrError) in
                Event.Kind(rawValue: try Self.wholeNumber(number))
            })
        case "since":
            since = Date(timeIntervalSince1970: TimeInterval(try Self.wholeNumber(value)))
        case "until":
            until = Date(timeIntervalSince1970: TimeInterval(try Self.wholeNumber(value)))
        case "limit":
            limit = try Self.wholeNumber(value)
        case "search":
            search = try Self.string(value)
        default:
            guard key.count == 2, key.first == "#", let letter = key.last, let name = TagName(letter) else { return }
            tags[name] = try Self.set(value) { $0 }
        }
    }

    /// The strings of a JSON array, each read with `read`.
    private static func set<Element: Hashable>(
        _ value: JSONValue,
        _ read: (String) throws(NostrError) -> Element
    ) throws(NostrError) -> Set<Element> {
        do throws(NostrError) {
            return Set(try strings(value).map(read))
        } catch {
            throw .malformedFilter
        }
    }

    /// A JSON number that's a whole number, zero or more.
    private static func wholeNumber(_ value: JSONValue) throws(NostrError) -> Int {
        guard case .number(let raw) = value, let number = Int(exactly: raw), number >= 0 else {
            throw .malformedFilter
        }
        return number
    }

    /// The strings of a JSON array.
    private static func strings(_ value: JSONValue) throws(NostrError) -> [String] {
        guard case .array(let elements) = value else { throw .malformedFilter }
        return try elements.map(string)
    }

    /// A JSON string's text.
    private static func string(_ value: JSONValue) throws(NostrError) -> String {
        guard case .string(let text) = value else { throw .malformedFilter }
        return text
    }
}

extension Filter: Codable {
    /// Reads a filter from its JSON object, as the decoder reads JSON.
    public init(from decoder: any Decoder) throws {
        try self.init(json: JSONValue(from: decoder))
    }

    /// Writes the filter as its JSON object.
    public func encode(to encoder: any Encoder) throws {
        try json.encode(to: encoder)
    }
}
