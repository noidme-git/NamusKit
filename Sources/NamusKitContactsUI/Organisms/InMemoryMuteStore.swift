import Foundation
import NamusKitIdentity
import Synchronization

/// Mutes kept in memory, for previews and tests: gone when the store goes.
///
/// ```swift
/// let profile = ContactProfileModel(
///     id: contact.id,
///     ownIdentity: identity.publicIdentity,
///     contacts: store,
///     delivery: InMemoryContactMessageDelivery(),
///     mutes: InMemoryMuteStore()
/// )
/// ```
public final class InMemoryMuteStore: MuteStore {
    private let ends = Mutex<[Fingerprint: Date]>([:])
    private let now: @Sendable () -> Date

    /// Creates a store with nobody muted.
    ///
    /// - Parameter now: The date by the app's clock, which mutes end by. Tests pass their clock's date.
    public init(now: @escaping @Sendable () -> Date = { Date() }) {
        self.now = now
    }

    /// When the mute on `person` ends; nil when they aren't muted, or their mute has ended.
    public func muteEnd(for person: Fingerprint) async throws -> Date? {
        let date = now()
        return ends.withLock { ends in
            guard let end = ends[person], end > date else { return nil }
            return end
        }
    }

    /// Mutes `person` until `end`, replacing any mute they had.
    public func mute(_ person: Fingerprint, until end: Date) async throws {
        ends.withLock { $0[person] = end }
    }

    /// Unmutes `person`.
    public func unmute(_ person: Fingerprint) async throws {
        ends.withLock { $0[person] = nil }
    }
}
