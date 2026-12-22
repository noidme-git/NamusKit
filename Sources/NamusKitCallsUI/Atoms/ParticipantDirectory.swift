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
    /// How to show the person whose calls carry `handle`; nil for someone the app can't name.
    ///
    /// Return a summary with ``ParticipantSummary/isKnown`` false to name someone the app doesn't know by what nobody
    /// can fake, such as the start of their key's fingerprint: the name their call carries stays apart, as their
    /// ``ParticipantSummary/claimedName``. The models show someone the directory can't name by a phone number or email
    /// address handle as it is, otherwise as "Unknown", not known either, with their call's name apart in the same
    /// way. They never show a generic handle, which only the app can read.
    func participant(for handle: CallHandle) -> ParticipantSummary?
}

extension ParticipantDirectory {
    /// How the kit shows the person whose calls carry `handle`: as the directory names them; else, not known, by a
    /// phone number or email address handle as it is, else as "Unknown". Whoever isn't known keeps the name their
    /// call carried apart, as their claimed name. A generic handle is never shown: only the app can read it.
    ///
    /// - Parameters:
    ///   - handle: Who the call is with.
    ///   - claimedName: The name the call carried, which nobody checked; nil for none.
    func summary(of handle: CallHandle, claimedName: String?) -> ParticipantSummary {
        // A handle, and a call's name, are what the caller or whoever rang the call said: clean them as a profile's
        // name, so they can't hide or reorder the text around them.
        let claimedName = Profile(name: claimedName).name
        if var named = participant(for: handle) {
            named.claimedName = named.isKnown ? nil : claimedName
            return named
        }
        let shownHandle = handle.kind == .generic ? nil : Profile(name: handle.value).name
        return ParticipantSummary(
            name: shownHandle ?? Words.unknownName,
            colorSeed: handle.value,
            isKnown: false,
            claimedName: claimedName
        )
    }
}
