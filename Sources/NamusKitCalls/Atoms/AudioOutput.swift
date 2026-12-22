/// Where a call's sound plays, as a person chooses it: the receiver at the ear, the speaker, or a device they
/// connected.
///
/// The app's ``CallMediaService`` says where the sound plays and where else it can, as ``AudioOutputs``, and sends it
/// to the one the person picks. NamusKitCallsRTC's `PeerCallMedia` does both over NamusKitRTC's audio session, whose
/// `AudioRoute` lists the devices themselves.
public enum AudioOutput: Sendable, Hashable, CaseIterable {
    /// The receiver, for a phone held to the ear.
    case receiver
    /// The device's own loudspeaker.
    case speaker
    /// Wired or USB headphones, or a headset.
    case headphones
    /// Bluetooth headphones, a headset or hearing aids.
    case bluetooth
    /// A car's audio.
    case car

    /// Whether it's a device the person connected, rather than the receiver or the speaker.
    public var isExternal: Bool {
        switch self {
        case .receiver, .speaker: false
        case .headphones, .bluetooth, .car: true
        }
    }
}

/// Where a call's sound plays now, and where else it can go, as the app's ``CallMediaService`` reports them.
public struct AudioOutputs: Sendable, Hashable {
    /// Where the sound plays now.
    public var current: AudioOutput
    /// Where it can go, in the order a menu shows them, ``current`` among them.
    public var available: [AudioOutput]

    /// Creates a report. `current` joins the outputs available, at their end, if they don't list it; each is listed
    /// once.
    public init(current: AudioOutput, available: [AudioOutput]) {
        self.current = current
        var outputs: [AudioOutput] = []
        for output in available + [current] where !outputs.contains(output) {
            outputs.append(output)
        }
        self.available = outputs
    }
}
