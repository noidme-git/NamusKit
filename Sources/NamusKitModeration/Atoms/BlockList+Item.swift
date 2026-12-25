import NamusKitCore

extension BlockList {
    /// What a person blocks: a person, a word or a topic in what others write, or one subject, such as an item or a
    /// conversation.
    ///
    /// Words and topics are kept as the person gave them, and matched against text folded as ``VisibilityPolicy``
    /// folds it, as whole words. A topic is matched as a word is; the two are kept apart for the app, which may list
    /// and offer them apart, such as a hashtag beside the words a person mutes.
    ///
    /// An item is coded as one text, its kind and its value joined by a colon ("person:…", "word:…", "topic:…",
    /// "subject:…"), so a list keyed by items is coded as an object. Its values are personal data: code that logs
    /// writes only its kind. Pure value code: it doesn't log.
    public enum Item: Sendable, Hashable, Codable, CodingKeyRepresentable {
        /// Everything a person makes, by the identifier the app knows them by.
        case person(PersonID)
        /// A word or phrase in what others write.
        case word(String)
        /// A topic, such as a hashtag, in what others write.
        case topic(String)
        /// One subject, such as an item or a conversation, and whatever sits in it.
        case subject(ContentID)

        /// The item as its coded text: its kind and its value, joined by a colon.
        var text: String {
            switch self {
            case .person(let person): "person:\(person.rawValue)"
            case .word(let word): "word:\(word)"
            case .topic(let topic): "topic:\(topic)"
            case .subject(let subject): "subject:\(subject.rawValue)"
            }
        }

        /// The item's kind, the one part of it a log may write.
        var kindName: String {
            String(text.prefix { $0 != ":" })
        }

        /// The item in its coded text; nil for an unknown kind, or a person or subject whose identifier is refused.
        init?(text: String) {
            guard let colon = text.firstIndex(of: ":") else { return nil }
            let value = String(text[text.index(after: colon)...])
            switch text[..<colon] {
            case "person":
                guard let person = PersonID(rawValue: value) else { return nil }
                self = .person(person)
            case "word":
                self = .word(value)
            case "topic":
                self = .topic(value)
            case "subject":
                guard let subject = ContentID(rawValue: value) else { return nil }
                self = .subject(subject)
            default:
                return nil
            }
        }

        /// Reads an item from its coded text.
        ///
        /// - Throws: `DecodingError.dataCorrupted` for an unknown kind, or an identifier a person or subject refuses.
        public init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            guard let item = Item(text: try container.decode(String.self)) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a block list item")
            }
            self = item
        }

        /// Writes the item as its coded text.
        public func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(text)
        }

        /// The item as a key, its coded text, for a list keyed by items.
        public var codingKey: any CodingKey {
            ItemKey(stringValue: text)
        }

        /// The item a key names; nil for a key that isn't an item's coded text.
        public init?<Key: CodingKey>(codingKey: Key) {
            self.init(text: codingKey.stringValue)
        }
    }
}

/// A key that is an item's coded text.
private struct ItemKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }

    init(stringValue: String) {
        self.stringValue = stringValue
    }

    init?(intValue: Int) {
        return nil
    }
}
