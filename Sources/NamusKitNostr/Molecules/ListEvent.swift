import Foundation

/// A list a person keeps (NIP-51), such as their bookmarks: items anyone may read, in the event's tags, and items only
/// they may, sealed to their own key in its content.
///
/// Every item is a tag: an `a` tag for an addressable event such as a listing, an `e` tag for a note, a `p` tag for a
/// person, a `t` tag for a topic. The private ones are written as a JSON array of tags and sealed with NIP-44 version 2
/// from the owner's key to itself, through the ``NostrSigner`` that signs the list, so only that key opens them. Lists
/// are replaceable: relays keep each person's newest of each kind, so the newest wins. A set, of a kind from 30000 to
/// 39999, keeps its `d` tag among its public items.
///
/// ```swift
/// let saved = ListEvent(kind: .bookmarks, privateItems: [.address(listing)])
/// let event = try await saved.event(sealedBy: signer, createdAt: .now).signed(by: signer)
/// let opened = try await ListEvent(opening: event, with: signer)
/// ```
///
/// A list is opened only as its owner's: another key's list is refused, even one whose sealed part that key sealed
/// for this one, and so is a list whose sealed part was changed or isn't a JSON array of tags. Text sealed with the
/// older NIP-04 isn't opened, so a caller that can't open a list leaves it as it is rather than replace what it
/// holds.
public struct ListEvent: Sendable, Hashable {
    /// The list's kind, such as ``Event/Kind/bookmarks``.
    public var kind: Event.Kind

    /// The items anyone may read, in order: the event's tags.
    public var publicItems: [Event.Tag]

    /// The items only the owner may read, in order: sealed to their own key in the event's content.
    public var privateItems: [Event.Tag]

    /// Creates a list.
    ///
    /// - Parameters:
    ///   - kind: The list's kind.
    ///   - publicItems: The items anyone may read; none by default.
    ///   - privateItems: The items only the owner may read; none by default.
    public init(kind: Event.Kind, publicItems: [Event.Tag] = [], privateItems: [Event.Tag] = []) {
        self.kind = kind
        self.publicItems = publicItems
        self.privateItems = privateItems
    }

    /// Reads `event` as the list of the signer's key, opening its private items with that key.
    ///
    /// - Parameters:
    ///   - event: A list event, signed by its author.
    ///   - owner: The key whose list it must be.
    /// - Throws: ``NostrError/authorMismatch`` when another key wrote the list;
    ///   ``NostrError/authenticationFailed`` when its sealed part was changed or wasn't sealed by this key for itself;
    ///   ``NostrError/malformedEvent`` when what it opens to isn't a JSON array of tags, each with a name; another
    ///   ``NostrError`` when the sealed part isn't a NIP-44 version 2 payload; and the ``SignerError`` the signer
    ///   throws when it can't or won't open it.
    public init(opening event: Event, with owner: some NostrSigner) async throws {
        guard event.author == owner.publicKey else { throw NostrError.authorMismatch }
        kind = event.kind
        publicItems = event.tags
        guard !event.content.isEmpty else {
            privateItems = []
            return
        }
        let text = try await Self.protocolErrors { () async throws(SignerError) in
            try await owner.open(event.content, from: owner.publicKey)
        }
        do {
            privateItems = try JSONDecoder().decode([Event.Tag].self, from: Data(text.utf8))
        } catch {
            throw NostrError.malformedEvent
        }
    }

    /// The list as an event for `owner` to sign: its public items as tags, and its private items sealed to `owner`'s
    /// own key as the content, which is empty when there are none.
    ///
    /// - Parameters:
    ///   - owner: The key whose list it is, which seals its private items and signs the event.
    ///   - createdAt: The event's date: make it later than the list it replaces, so relays keep this one.
    /// - Throws: ``NostrError/invalidPlaintextLength`` when the private items are too long to seal, and the
    ///   ``SignerError`` the signer throws when it can't or won't seal them.
    public func event(sealedBy owner: some NostrSigner, createdAt: Date) async throws -> UnsignedEvent {
        var content = ""
        if !privateItems.isEmpty {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .withoutEscapingSlashes
            guard let items = String(bytes: try encoder.encode(privateItems), encoding: .utf8) else {
                preconditionFailure("JSON is always UTF-8")
            }
            content = try await Self.protocolErrors { () async throws(SignerError) in
                try await owner.seal(items, for: owner.publicKey)
            }
        }
        return UnsignedEvent(
            author: owner.publicKey, kind: kind, tags: publicItems, content: content, createdAt: createdAt
        )
    }
}

extension ListEvent {
    /// What `body` returns, with what the signer found wrong with the list, ``SignerError/malformed(_:)``, given as
    /// its ``NostrError``, as the list's own problems are, and the signer's other errors as they are.
    private static func protocolErrors<Value>(
        _ body: () async throws(SignerError) -> Value
    ) async throws -> Value {
        do throws(SignerError) {
            return try await body()
        } catch .malformed(let error) {
            throw error
        }
    }
}
