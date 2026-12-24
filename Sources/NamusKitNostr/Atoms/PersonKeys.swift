import NamusKitCore

/// How an app's people map to Nostr keys: the key a person signs with, and the person a key belongs to.
///
/// Kits that read and write people's events take one, so each names a key's owner by the `PersonID` the app knows
/// them by, and two kits never name one person two ways. ``npub`` is the neutral mapping, where a person's ID is their
/// key's `npub`; an app that tells people apart by something else, such as another key, passes its own.
///
/// ```swift
/// let keys = PersonKeys(key: { contacts.nostrKey(of: $0) }, person: { contacts.person(withNostrKey: $0) })
/// ```
public struct PersonKeys: Sendable {
    private let keyOfPerson: @Sendable (PersonID) -> PublicKey?
    private let personOfKey: @Sendable (PublicKey) -> PersonID?

    /// A mapping that asks the app.
    ///
    /// - Parameters:
    ///   - key: The key a person signs with; nil when the app knows none.
    ///   - person: The person a key belongs to; nil when it's no one the app knows.
    public init(
        key: @escaping @Sendable (PersonID) -> PublicKey?,
        person: @escaping @Sendable (PublicKey) -> PersonID?
    ) {
        keyOfPerson = key
        personOfKey = person
    }

    /// The key `person` signs with; nil when the mapping knows none.
    public func key(for person: PersonID) -> PublicKey? {
        keyOfPerson(person)
    }

    /// The person `key` belongs to; nil when the mapping knows no one by it.
    public func person(for key: PublicKey) -> PersonID? {
        personOfKey(key)
    }
}
