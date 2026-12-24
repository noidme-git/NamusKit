import Foundation
import NamusKitCore

/// A post filed in an area, for any feed of posts tied to a place: a notice for the neighbourhood, something lost or
/// found, a listing, or a message in a nearby channel. Its `Body` is the feed's own content, which the backend's
/// adapter encodes.
///
/// ```swift
/// struct Notice: Sendable, Hashable { var text: String }
///
/// let draft = AreaPost<Notice>.Draft(body: Notice(text: "Found: a blue umbrella"), scope: scope, topics: ["found"])
/// let publication = try await service.publish(draft, key: AreaPost<Notice>.WriteKey())
/// ```
///
/// The backend names each version of a post with an ``ID``, and a replaceable post with an ``Address`` too, which
/// every version shares. The types nested here, the identifiers among them, are distinct for each `Body`: an
/// `AreaPost<Notice>.ID` isn't an `AreaPost<Listing>.ID`, so one feed's identifiers never stand for another's.
///
/// Pure value code: it doesn't log. The code that logs a post writes its identifiers only redacted, and never its
/// body, its author, its words or its cells.
public struct AreaPost<Body: Sendable & Hashable>: Sendable, Hashable, Identifiable {
    /// The backend's name for this version of the post, such as an event's ID.
    public var id: ID
    /// Who posted it: the person whose key signed it, as the app knows them.
    public var author: PersonID
    /// A replaceable post's lasting name, which every version shares; nil for a post that isn't replaceable.
    public var address: Address?
    /// Where it's filed.
    public var scope: AreaScope
    /// What it's about, such as a category or a hashtag: the app's own words, which a query matches exactly.
    public var topics: Set<String>
    /// Coarse facts to narrow by, such as a price band: the app's own words, which a query matches exactly.
    public var labels: Set<String>
    /// When its author made this version.
    public var creationDate: Date
    /// When the post stops being served; nil for one that lasts until it's withdrawn.
    public var expirationDate: Date?
    /// The feed's own content.
    public var body: Body

    /// Creates a post as its backend gave it.
    ///
    /// - Parameters:
    ///   - id: The backend's name for this version.
    ///   - author: Who posted it.
    ///   - address: A replaceable post's lasting name; nil by default, for a post that isn't replaceable.
    ///   - scope: Where it's filed.
    ///   - topics: What it's about; none by default.
    ///   - labels: Coarse facts to narrow by; none by default.
    ///   - creationDate: When its author made this version.
    ///   - expirationDate: When it stops being served; nil by default, for a post that lasts.
    ///   - body: The feed's own content.
    public init(
        id: ID,
        author: PersonID,
        address: Address? = nil,
        scope: AreaScope,
        topics: Set<String> = [],
        labels: Set<String> = [],
        creationDate: Date,
        expirationDate: Date? = nil,
        body: Body
    ) {
        self.id = id
        self.author = author
        self.address = address
        self.scope = scope
        self.topics = topics
        self.labels = labels
        self.creationDate = creationDate
        self.expirationDate = expirationDate
        self.body = body
    }

    /// Whether the post has expired at `date`: from its expiration date on. A post without one never expires.
    public func isExpired(at date: Date) -> Bool {
        expirationDate.map { $0 <= date } ?? false
    }
}

extension AreaPost {
    /// The backend's name for one version of a post, such as an event's ID: 1 to 128 bytes of UTF-8, compared as it
    /// is and never shown.
    public struct ID: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The backend's text for the version.
        public let rawValue: String

        /// Creates a post's identifier from the backend's text; nil for empty text or text over 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }

    /// The backend's lasting name for a replaceable post, the same for every version: made from its author and its
    /// ``Key``, in 1 to 128 bytes of UTF-8, compared as it is and never shown.
    public struct Address: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The backend's text for the address.
        public let rawValue: String

        /// Creates an address from the backend's text; nil for empty text or text over 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }

    /// The author's own name for a replaceable post, which its ``Address`` is made from: 1 to 128 bytes of UTF-8,
    /// compared as it is and never shown. Publishing again with the same key replaces the post.
    ///
    /// A backend may take fewer bytes, since the address made from the key and its author holds at most 128; one it
    /// can't address is refused as ``AreaPostError/invalid(field:)``.
    public struct Key: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The author's text for the post.
        public let rawValue: String

        /// Creates a key from the author's text; nil for empty text or text over 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }

    /// A write's identifier, made on this device, which a service answers once: a publish or a withdrawal sent again
    /// with a key whose write succeeded gets that answer, so trying again after a lost answer never posts twice, and
    /// one sent again after a write that threw is tried again, as ``AreaPostService`` says. It holds 1 to 128 bytes of
    /// UTF-8, compared as it is and never shown.
    public struct WriteKey: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The key's text.
        public let rawValue: String

        /// Creates a new, random key, for a write made on this device.
        public init() {
            self = .random()
        }

        /// Creates a write key from its text, such as one kept to try a write again; nil for empty text or text over
        /// 128 bytes.
        public init?(rawValue: String) {
            guard IdentifierLimits.wire.admits(rawValue) else { return nil }
            self.rawValue = rawValue
        }
    }
}
