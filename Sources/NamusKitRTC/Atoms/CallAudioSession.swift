/// The system's audio session as a call uses it: its setup, activation, the speaker, the devices that can carry the
/// call, its route and its events.
///
/// `SystemCallAudioSession` is AVAudioSession's, on iOS only; ``InMemoryCallAudioSession`` stands in for tests and the
/// Mac. ``CallAudio`` drives one for a call.
public protocol CallAudioSession: Sendable {
    /// Sets the session up for a call: its category, mode and options.
    func configure(_ configuration: AudioSessionConfiguration) async throws(RTCError)
    /// Turns the session on or off. Turned off, it tells other apps they may play again.
    func setActive(_ isActive: Bool) async throws(RTCError)
    /// Sends the sound to the speaker, or back where the route has it: the receiver or a headset.
    func setSpeaker(_ isOn: Bool) async throws(RTCError)
    /// The devices that can carry the call's sound both ways now, by kind: the device's own microphone, and each
    /// headset, hands-free device, car or USB device connected.
    func availableInputs() async -> [AudioPort]
    /// Has the call's sound go both ways through the first of the ``availableInputs()`` of kind `port`, or through the
    /// device the system chooses, for nil. The speaker, once asked for, stays until it's let go.
    ///
    /// - Throws: ``RTCError/audioPortUnavailable`` when no device of that kind is connected.
    func setPreferredInput(_ port: AudioPort?) async throws(RTCError)
    /// Where the sound goes and comes from now.
    func currentRoute() async -> AudioRoute
    /// What happens to the session from now on: interruptions, route changes, media services reset. One consumer reads
    /// it.
    func events() async -> AsyncStream<AudioSessionEvent>
}

/// How a call sets the audio session up.
public struct AudioSessionConfiguration: Sendable, Hashable {
    /// The session's mode, which decides its voice processing and the default route.
    public enum Mode: Sendable, Hashable {
        /// For voice: echo cancelled, the sound on the receiver unless the speaker is asked for. Video calls can use it
        /// too, to keep the speaker the app's choice.
        case voiceChat
        /// For video: echo cancelled, the sound on the speaker by default.
        case videoChat
    }

    /// The session's mode.
    public var mode: Mode
    /// Whether Bluetooth hands-free (HFP) headsets may carry the call, both ways.
    public var allowsBluetoothHandsFree: Bool
    /// Whether Bluetooth A2DP devices, which only play, may carry the sound out; the microphone then stays the
    /// device's own.
    public var allowsBluetoothA2DP: Bool
    /// How much audio the hardware moves at once; WebRTC works in 10 ms blocks, so 10 ms keeps the delay down.
    public var ioBufferDuration: Duration

    /// Creates a configuration.
    public init(
        mode: Mode = .voiceChat,
        allowsBluetoothHandsFree: Bool = true,
        allowsBluetoothA2DP: Bool = true,
        ioBufferDuration: Duration = .milliseconds(10)
    ) {
        self.mode = mode
        self.allowsBluetoothHandsFree = allowsBluetoothHandsFree
        self.allowsBluetoothA2DP = allowsBluetoothA2DP
        self.ioBufferDuration = ioBufferDuration
    }
}

/// A kind of audio device a route goes through, never its name: a device's name can be a person's.
public enum AudioPort: Sendable, Hashable {
    /// The receiver at the ear.
    case receiver
    /// The built-in speaker.
    case speaker
    /// The built-in microphone.
    case builtInMicrophone
    /// Wired headphones or a headset.
    case wiredHeadset
    /// A Bluetooth hands-free (HFP) device, which plays and records.
    case bluetoothHandsFree
    /// A Bluetooth A2DP device, which only plays.
    case bluetoothA2DP
    /// A Bluetooth Low Energy device, such as a hearing aid.
    case bluetoothLowEnergy
    /// A car's audio.
    case car
    /// AirPlay.
    case airPlay
    /// A USB device.
    case usb
    /// Anything else.
    case other
}

/// Where a call's sound goes and comes from.
public struct AudioRoute: Sendable, Hashable {
    /// The devices playing the sound.
    public var outputs: [AudioPort]
    /// The devices recording it.
    public var inputs: [AudioPort]

    /// Creates a route.
    public init(outputs: [AudioPort], inputs: [AudioPort] = []) {
        self.outputs = outputs
        self.inputs = inputs
    }

    /// Whether the sound plays at the ear, on the receiver.
    public var isAtReceiver: Bool {
        outputs.first == .receiver
    }
}

/// What happens to the audio session.
public enum AudioSessionEvent: Sendable, Hashable {
    /// Why the route changed.
    public enum RouteChangeReason: Sendable, Hashable {
        /// A device came, such as a headset plugged in.
        case newDeviceAvailable
        /// The device in use went, such as a headset unplugged or a car left.
        case oldDeviceUnavailable
        /// The app, or the person in a menu, chose another route.
        case override
        /// The category changed.
        case categoryChange
        /// Anything else.
        case other
    }

    /// Another app's or the system's audio took the session, such as a phone call or an alarm.
    case interruptionBegan
    /// The interruption ended; `shouldResume` says the system expects the call's audio back.
    case interruptionEnded(shouldResume: Bool)
    /// The route changed.
    case routeChanged(RouteChangeReason, AudioRoute)
    /// The media services restarted: the session must be set up and turned on again.
    case mediaServicesReset
}

extension AudioPort {
    /// The port's name, for logs.
    var logName: String {
        switch self {
        case .receiver: "receiver"
        case .speaker: "speaker"
        case .builtInMicrophone: "builtInMicrophone"
        case .wiredHeadset: "wiredHeadset"
        case .bluetoothHandsFree: "bluetoothHandsFree"
        case .bluetoothA2DP: "bluetoothA2DP"
        case .bluetoothLowEnergy: "bluetoothLowEnergy"
        case .car: "car"
        case .airPlay: "airPlay"
        case .usb: "usb"
        case .other: "other"
        }
    }
}

extension AudioRoute {
    /// The outputs' kinds, for logs: "receiver", "bluetoothHandsFree", or "none".
    var logName: String {
        outputs.isEmpty ? "none" : outputs.map(\.logName).joined(separator: "+")
    }
}

extension AudioSessionEvent.RouteChangeReason {
    /// The reason's name, for logs.
    var logName: String {
        switch self {
        case .newDeviceAvailable: "newDeviceAvailable"
        case .oldDeviceUnavailable: "oldDeviceUnavailable"
        case .override: "override"
        case .categoryChange: "categoryChange"
        case .other: "other"
        }
    }
}

extension AudioSessionEvent {
    /// The event's name, for logs: "interruption began", "route change for oldDeviceUnavailable to receiver".
    var logName: String {
        switch self {
        case .interruptionBegan: "interruption began"
        case .interruptionEnded(let shouldResume): "interruption ended, resume \(shouldResume)"
        case .routeChanged(let reason, let route): "route change for \(reason.logName) to \(route.logName)"
        case .mediaServicesReset: "media services reset"
        }
    }
}
