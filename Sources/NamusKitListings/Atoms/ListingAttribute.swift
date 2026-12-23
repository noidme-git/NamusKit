import Foundation
import NamusKitCore

/// One thing a category's listings say about what they offer, such as a bicycle's frame size, a flat's bedrooms or a
/// job's hours: its kind of value, whether it's required, when it's asked, and where it's used.
///
/// Its title, help and options are the backend's words, shown as they are. A listing's value for it is an
/// ``AttributeValue`` in ``ListingContent/attributes``.
///
/// ```swift
/// ListingAttribute(
///     key: furnishedKey,
///     title: "Furnished",
///     kind: .choice(.init(options: .listed([furnished, partly, unfurnished]))),
///     isRequired: true,
///     condition: .chosen(propertyTypeKey, anyOf: ["flat", "house"])
/// )
/// ```
public struct ListingAttribute: Sendable, Hashable, Codable, Identifiable {
    /// The attribute's identifier in its schema.
    public var key: Key
    /// The attribute's name, in the backend's words.
    public var title: String
    /// What kind of value it takes.
    public var kind: Kind
    /// Whether a listing must have a value for it while it's asked.
    public var isRequired: Bool
    /// A hint for the person filling it in, in the backend's words; nil for none.
    public var help: String?
    /// When the attribute is asked, checked and shown: only while the condition holds. Nil: always. It names only
    /// attributes before this one in the schema.
    public var condition: Condition?
    /// Where the attribute is used: in the form, the filters, a listing's details.
    public var uses: Uses
    /// Whether its value can't change once the listing has been live.
    public var isFixedOnceLive: Bool

    /// The attribute's identifier: its key.
    public var id: Key {
        key
    }

    /// Creates an attribute.
    ///
    /// - Parameters:
    ///   - key: Its identifier in the schema.
    ///   - title: Its name, in the backend's words.
    ///   - kind: What kind of value it takes.
    ///   - isRequired: Whether a listing must have a value while it's asked.
    ///   - help: A hint for the person filling it in; nil for none.
    ///   - condition: When it's asked; nil for always.
    ///   - uses: Where it's used; the form, the filters and the details by default.
    ///   - isFixedOnceLive: Whether its value can't change once the listing has been live.
    public init(
        key: Key,
        title: String,
        kind: Kind,
        isRequired: Bool = false,
        help: String? = nil,
        condition: Condition? = nil,
        uses: Uses = .standard,
        isFixedOnceLive: Bool = false
    ) {
        self.key = key
        self.title = title
        self.kind = kind
        self.isRequired = isRequired
        self.help = help
        self.condition = condition
        self.uses = uses
        self.isFixedOnceLive = isFixedOnceLive
    }
}

extension ListingAttribute {
    /// An attribute's identifier in its schema, as the backend names it: 1 to 128 bytes of UTF-8, compared as it is
    /// and never shown.
    public struct Key: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The backend's text for the attribute.
        public let rawValue: String

        /// Creates an attribute's key from the backend's text; nil for empty text or text over 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }

    /// What kind of value an attribute takes, with the rules its values follow.
    public enum Kind: Sendable, Hashable, Codable {
        /// Text of a length in characters, on one line or several.
        case text(length: ClosedRange<Int>, isMultiline: Bool)
        /// A number within `bounds` (nil: any), a whole number of `step`s from the lower bound or zero (nil: any
        /// number), of what `measure` says.
        case number(bounds: ClosedRange<Decimal>?, step: Decimal?, measure: Measure)
        /// An amount of money, never below zero, within `bounds` (nil: any), due once or per `period`, as for a deposit
        /// or pay.
        case money(bounds: ClosedRange<Decimal>?, period: Listing.Pricing.Period?)
        /// One or more of a list of options.
        case choice(Choice)
        /// Yes or no.
        case flag
        /// A day, within `daysFromToday` of the day it's checked on (nil: any day), as for when a flat is free.
        case date(daysFromToday: ClosedRange<Int>?)
    }

    /// The options an attribute chooses from, and how many may be chosen.
    public struct Choice: Sendable, Hashable, Codable {
        /// Where the options come from.
        public var options: Options
        /// Whether more than one may be chosen.
        public var allowsMultiple: Bool
        /// How many may be chosen when more than one may; nil for any number.
        public var chosenCount: ClosedRange<Int>?
        /// Whether the list is long enough to read with a search field and an index.
        public var isSearchable: Bool

        /// Creates a choice.
        ///
        /// - Parameters:
        ///   - options: Where the options come from.
        ///   - allowsMultiple: Whether more than one may be chosen.
        ///   - chosenCount: How many may be chosen when more than one may; nil for any.
        ///   - isSearchable: Whether the list is read with a search field and an index.
        public init(
            options: Options,
            allowsMultiple: Bool = false,
            chosenCount: ClosedRange<Int>? = nil,
            isSearchable: Bool = false
        ) {
            self.options = options
            self.allowsMultiple = allowsMultiple
            self.chosenCount = chosenCount
            self.isSearchable = isSearchable
        }
    }

    /// One option of a choice.
    public struct Option: Sendable, Hashable, Codable, Identifiable {
        /// The option's identifier, which a chosen value holds.
        public var id: String
        /// The option's name, in the backend's words.
        public var title: String
        /// Other words a search for the option matches, in the backend's words.
        public var searchTerms: [String]
        /// The group a long list shows the option under; nil for none.
        public var group: Group?
        /// When the option is offered: only while the condition holds. Nil: always. It names only attributes before
        /// the option's own in the schema.
        public var condition: Condition?

        /// Creates an option.
        ///
        /// - Parameters:
        ///   - id: Its identifier, which a chosen value holds.
        ///   - title: Its name, in the backend's words.
        ///   - searchTerms: Other words a search for it matches.
        ///   - group: The group it's shown under; nil for none.
        ///   - condition: When it's offered; nil for always.
        public init(
            id: String,
            title: String,
            searchTerms: [String] = [],
            group: Group? = nil,
            condition: Condition? = nil
        ) {
            self.id = id
            self.title = title
            self.searchTerms = searchTerms
            self.group = group
            self.condition = condition
        }
    }

    /// When an attribute is asked or an option offered, from the values of the attributes before it in its schema.
    ///
    /// ``CategoryTree`` refuses a catalogue whose condition names any other attribute; a schema's checks read such an
    /// attribute as one with no value.
    public indirect enum Condition: Sendable, Hashable, Codable {
        /// The attribute's chosen options include any of these.
        case chosen(Key, anyOf: Set<String>)
        /// The attribute's flag is on.
        case isOn(Key)
        /// Every one of these holds; with none, it holds.
        case all([Condition])
        /// At least one of these holds; with none, it doesn't.
        case any([Condition])
        /// This doesn't hold.
        case not(Condition)
    }

    /// Where an attribute is used.
    public struct Uses: OptionSet, Sendable, Hashable, Codable {
        /// The uses, one bit each.
        public let rawValue: Int

        /// Creates a set of uses from their bits.
        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        /// Asked in the form a listing is written in.
        public static let entry = Uses(rawValue: 1 << 0)
        /// Offered as a filter on the results.
        public static let filter = Uses(rawValue: 1 << 1)
        /// Offered as a filter beside the results, without opening the filters.
        public static let quickFilter = Uses(rawValue: 1 << 2)
        /// Shown in a listing's details.
        public static let details = Uses(rawValue: 1 << 3)
        /// Shown among a listing's key facts, near its title.
        public static let keySpec = Uses(rawValue: 1 << 4)
        /// Asked in the form, offered as a filter and shown in the details.
        public static let standard: Uses = [.entry, .filter, .details]
    }
}

extension ListingAttribute.Choice {
    /// Where a choice's options come from.
    public enum Options: Sendable, Hashable, Codable {
        /// Listed in the schema, each perhaps offered only under a condition.
        case listed([ListingAttribute.Option])
        /// Loaded from the backend for the values of the attributes named, such as the models of the make
        /// chosen.
        case loaded(dependsOn: [ListingAttribute.Key])
    }
}

extension ListingAttribute.Option {
    /// A group of options in a long list, such as the makes that start with one letter.
    public struct Group: Sendable, Hashable, Codable {
        /// The group's heading, in the backend's words.
        public var title: String
        /// The group's short form in a list's index, such as "A"; nil to leave it out of the index.
        public var indexTitle: String?

        /// Creates a group.
        ///
        /// - Parameters:
        ///   - title: Its heading, in the backend's words.
        ///   - indexTitle: Its short form in the index; nil to leave it out.
        public init(title: String, indexTitle: String? = nil) {
            self.title = title
            self.indexTitle = indexTitle
        }
    }
}
