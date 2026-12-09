import NamusKitCalls
import NamusKitContacts

/// How the app shows the people its calls are with, each known by the `CallHandle` their calls carry.
///
/// NamusKitCalls knows people only by their handles, which are opaque values only the app can map back to a person;
/// the app knows their names. A ``CallScreenModel`` and a ``CallHistoryModel`` ask the directory about everyone they
/// show, on the main actor, so make it a snapshot the app keeps current, such as a ``ContactParticipantDirectory``
/// made from its contacts, and give the models a new one when a name or a picture changes.
///
/// ```swift
/// struct Team: ParticipantDirectory {
///     var people: [String: String]
///
///     func participant(for handle: CallHandle) -> ParticipantSummary? {
///         people[handle.value].map { ParticipantSummary(name: $0, colorSeed: handle.value) }
///     }
/// }
/// ```
public protocol ParticipantDirectory: Sendable {
    /// How to show the person whose calls carry `handle`; nil for someone the app doesn't know.
    ///
    /// The models show someone unknown by the name their call carries, if it has one, or a phone number or email
    /// address handle as it is; otherwise as "Unknown". They never show a generic handle, which only the app can read.
    func participant(for handle: CallHandle) -> ParticipantSummary?
}

extension ParticipantDirectory {
    /// How the kit shows the person whose calls carry `handle`: as the directory knows them, else by the name their
    /// call carries, cleaned as a contact's name is, else by a phone number or email address handle as it is, else as
    /// "Unknown". A generic handle is never shown: only the app can read it.
    func summary(of handle: CallHandle, displayName: String?) -> ParticipantSummary {
        if let known = participant(for: handle) {
            return known
        }
        // A call's name, and a handle, are what the caller or whoever rang the call said: clean them as a profile's
        // name, so they can't hide or reorder the text around them.
        let shownHandle = handle.kind == .generic ? nil : handle.value
        let name = Profile(name: displayName).name ?? Profile(name: shownHandle).name
        return ParticipantSummary(name: name ?? Words.unknownName, colorSeed: handle.value)
    }
}
