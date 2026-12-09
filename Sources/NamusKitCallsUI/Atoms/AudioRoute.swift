/// Where a call's sound goes: the earpiece, the loudspeaker, or a device the person connected.
///
/// The app knows which are there and which is in use, from its audio session, and tells a ``CallScreenModel`` through
/// ``CallScreenModel/reportAudioRoute(_:available:)``; the person picks one through
/// ``CallScreenModel/selectAudioRoute(_:)``, which the model passes to the app's ``CallMediaControls``.
public enum AudioRoute: Sendable, Hashable, CaseIterable {
    /// The earpiece, for a phone held to the ear.
    case receiver
    /// The device's own loudspeaker.
    case speaker
    /// Wired or USB headphones, or a headset.
    case headphones
    /// Bluetooth headphones, a headset or hearing aids.
    case bluetooth
    /// A car's audio.
    case car

    /// Whether the route is a device the person connected, rather than the earpiece or the loudspeaker.
    public var isExternal: Bool {
        switch self {
        case .receiver, .speaker: false
        case .headphones, .bluetooth, .car: true
        }
    }

    /// The route's name, for logs: its kind, never a device's own name.
    var logName: String {
        switch self {
        case .receiver: "receiver"
        case .speaker: "speaker"
        case .headphones: "headphones"
        case .bluetooth: "bluetooth"
        case .car: "car"
        }
    }
}
