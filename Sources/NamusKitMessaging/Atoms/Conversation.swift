import Foundation
import NamusKitIdentity

/// A conversation: with one person, or among the members of a group.
///
/// A conversation with one person is keyed by that person's ``NamusKitIdentity/Fingerprint``, so there is exactly one
/// per person: every message to or from them lands in it, whichever transport carried it. A group's conversation is
/// keyed by the group's own identifier, which the app or a groups kit gives it, and its members come from the
/// ``GroupMembership`` the ``Messenger`` reads, never from the conversation.
///
/// ```swift
/// let chat = Conversation(with: contact)          // one person
/// let team = Conversation(group: "team-42")       // a group
/// ```
public struct Conversation: Sendable, Hashable, Identifiable {
    /// What a conversation is keyed by.
    public enum ID: Sendable, Hashable, LosslessStringConvertible {
        /// The conversation with the person whose public identity has this fingerprint.
        case direct(Fingerprint)
        /// The conversation of the group with this identifier.
        case group(String)

        /// Whether the conversation is with one person or a group.
        public var kind: Kind {
            switch self {
            case .direct: .direct
            case .group: .group
            }
        }

        /// The ID as text, for links and for keying the app's own data: `direct:` then the fingerprint's 64 hexadecimal
        /// digits, or `group:` then the group's identifier.
        public var description: String {
            switch self {
            case .direct(let person): "direct:\(person.hexEncodedString())"
            case .group(let id): "group:\(id)"
            }
        }

        /// Reads an ID from its ``description``; nil for text that isn't one.
        public init?(_ description: String) {
            if description.hasPrefix("direct:") {
                guard let person = try? Fingerprint(hexEncoded: String(description.dropFirst("direct:".count))) else {
                    return nil
                }
                self = .direct(person)
            } else if description.hasPrefix("group:") {
                let id = String(description.dropFirst("group:".count))
                guard Self.isValidGroupID(id) else { return nil }
                self = .group(id)
            } else {
                return nil
            }
        }

        /// The longest group identifier, in UTF-8 bytes.
        static let maximumGroupIDByteCount = 128

        /// Whether `id` can identify a group: not empty, and no longer than ``maximumGroupIDByteCount``.
        static func isValidGroupID(_ id: String) -> Bool {
            !id.isEmpty && id.utf8.count <= maximumGroupIDByteCount
        }
    }

    /// Whether a conversation is with one person or among the members of a group.
    public enum Kind: Sendable, Hashable {
        /// With one person.
        case direct
        /// Among the members of a group.
        case group
    }

    /// The conversation's key: the person's fingerprint, or the group's identifier.
    public let id: ID

    /// The other person of a conversation with one person, whom its messages are sealed to; nil for a group's, whose
    /// members come from the messenger's ``GroupMembership``.
    public let person: PublicIdentity?

    /// A name to show for the conversation, or nil to show the person's or the members' names.
    public var title: String?

    /// Whether the person muted the conversation, so new messages don't alert them.
    public var isMuted: Bool

    /// Whether the person archived the conversation, to keep it out of their main list.
    public var isArchived: Bool

    /// Whether the conversation is a request: someone the app doesn't know yet started it, and the person hasn't
    /// accepted it.
    ///
    /// A ``Messenger`` starts one when its sender policy says ``SenderDecision/holdAsRequest``, and sends no receipt
    /// for what arrives in it until ``Messenger/acceptRequest(_:)``. Only a conversation with one person is a request.
    public var isRequest: Bool

    /// Whether the conversation is with one person or a group.
    public var kind: Kind {
        id.kind
    }

    /// Creates the conversation with one person.
    ///
    /// - Parameters:
    ///   - person: The person's public identity.
    ///   - title: A name to show, or nil for the person's.
    ///   - isMuted: Whether new messages don't alert; false by default.
    ///   - isArchived: Whether it's kept out of the main list; false by default.
    ///   - isRequest: Whether it's a request the person hasn't accepted; false by default.
    public init(
        with person: PublicIdentity,
        title: String? = nil,
        isMuted: Bool = false,
        isArchived: Bool = false,
        isRequest: Bool = false
    ) {
        id = .direct(person.fingerprint)
        self.person = person
        self.title = title
        self.isMuted = isMuted
        self.isArchived = isArchived
        self.isRequest = isRequest
    }

    /// Creates a group's conversation. Its members are the group's, as the messenger's ``GroupMembership`` keeps them.
    ///
    /// - Parameters:
    ///   - group: The group's identifier: not empty, and at most 128 bytes of UTF-8.
    ///   - title: The group's name, or nil.
    ///   - isMuted: Whether new messages don't alert; false by default.
    ///   - isArchived: Whether it's kept out of the main list; false by default.
    public init(group: String, title: String? = nil, isMuted: Bool = false, isArchived: Bool = false) {
        id = .group(group)
        person = nil
        self.title = title
        self.isMuted = isMuted
        self.isArchived = isArchived
        isRequest = false
    }

    /// Whether the conversation is well formed: one with a person holds that person, and a group's has a valid
    /// identifier and isn't a request.
    var isValid: Bool {
        switch id {
        case .direct(let fingerprint):
            person?.fingerprint == fingerprint
        case .group(let group):
            person == nil && !isRequest && ID.isValidGroupID(group)
        }
    }
}
