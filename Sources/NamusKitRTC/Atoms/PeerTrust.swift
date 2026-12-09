/// Whether the person at the other end of an incoming call is someone this device knows.
///
/// It decides what a ringing call may do before it's accepted: gathering candidates tells the caller this device's
/// addresses, so only a contact's call may gather while it rings (``ICEPolicy/GatheringWhileRinging``); a stranger
/// learns nothing until the person accepts.
public enum PeerTrust: Sendable, Hashable {
    /// Someone the person added: their call may connect while it rings, so it's through the moment it's accepted.
    case contact
    /// Anyone else: their call gathers nothing, and learns no address, before it's accepted.
    case stranger
}

extension PeerTrust {
    /// "contact" or "stranger", for logs.
    package var logName: String {
        self == .contact ? "contact" : "stranger"
    }
}
