import Foundation
import NamusKitIdentity

/// Where an app keeps whom the person muted: the store a contact's profile mutes and unmutes them through.
///
/// What a mute does is the app's: quieter notifications, a conversation that doesn't count as unread. Its
/// requirements read like NamusKitNotifications' `MuteList`, so an app can keep mutes there, keyed by the person's
/// fingerprint:
///
/// ```swift
/// struct Mutes: MuteStore {
///     let list: MuteList
///
///     func muteEnd(for person: Fingerprint) async throws -> Date? { list.muteEnd(for: person.description) }
///     func mute(_ person: Fingerprint, until end: Date) async throws { try list.mute(person.description, until: end) }
///     func unmute(_ person: Fingerprint) async throws { try list.unmute(person.description) }
/// }
/// ```
///
/// ``InMemoryMuteStore`` keeps mutes for previews and tests.
public protocol MuteStore: Sendable {
    /// When the mute on `person` ends: `Date.distantFuture` for one that doesn't, and nil when they aren't muted, or
    /// their mute has ended.
    func muteEnd(for person: Fingerprint) async throws -> Date?

    /// Mutes `person` until `end`, replacing any mute they had. `Date.distantFuture` mutes them until they're
    /// unmuted.
    func mute(_ person: Fingerprint, until end: Date) async throws

    /// Unmutes `person`. Unmuting someone who isn't muted does nothing.
    func unmute(_ person: Fingerprint) async throws
}
