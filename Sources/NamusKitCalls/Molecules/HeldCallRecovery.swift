import Foundation

/// Which calls the system held for another call, and didn't give back, are taken off hold.
///
/// When a phone call comes in during an app's call and the person picks "Hold & Accept", the system holds the app's
/// call. It gives the call back when the person ends the phone call, but not when the phone call's other side hangs
/// up first, and then nothing would: the app's call stays silent both ways. So once every other call on the device
/// is over, a call the system still holds is taken off hold.
enum HeldCallRecovery {
    /// A call on the device as the system's call observer sees it: the app's, a phone call, or another app's.
    struct ObservedCall: Equatable {
        let id: UUID
        let hasEnded: Bool
        let isOnHold: Bool
    }

    /// Whether a hold of call `id` is one for a call that isn't the app's, such as a phone call: another call is going
    /// on the device that isn't one of `appCalls`.
    ///
    /// Only such a hold is taken back once the other call is over. A hold for the app's own second call is the same
    /// whoever asked for it, the app as the person answers in its screens or the system as they pick "Hold & Accept"
    /// on its screen: the held call stays held.
    static func isHeldForOtherCall(_ id: UUID, appCalls: Set<UUID>, observed: [ObservedCall]) -> Bool {
        observed.contains { $0.id != id && !appCalls.contains($0.id) && !$0.hasEnded }
    }

    /// Of the calls the system held for another call, those to take off hold now: still on hold, with no other
    /// call going on the device.
    static func callsToResume(systemHeld: Set<UUID>, observed: [ObservedCall]) -> [UUID] {
        let othersGoing = observed.contains { !systemHeld.contains($0.id) && !$0.hasEnded }
        guard !othersGoing else { return [] }
        return observed.filter { systemHeld.contains($0.id) && $0.isOnHold && !$0.hasEnded }.map(\.id)
    }
}
