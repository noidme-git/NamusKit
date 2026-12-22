#if os(iOS)
import AVFAudio
import Foundation
import NamusKitCore
import Synchronization

/// The system's audio session for calls, through AVAudioSession: play and record, in voice or video chat mode, with
/// Bluetooth allowed, and its interruptions, route changes and media services resets as events.
///
/// A WebRTC build that wraps the audio session in its own type, to lock it while its audio unit runs, can stand in for
/// this one by implementing ``CallAudioSession`` over that type.
///
/// AVAudioSession is safe to use from any thread, which is what lets this type be shared between tasks. Its calls
/// that can block for a while, setting the category, turning the session on or off and overriding the output, run on
/// a serial queue of the session's own, off Swift's cooperative threads. Event streams it handed out finish when it's
/// released. It logs under "rtc.audio-session", naming devices only by kind.
public final class SystemCallAudioSession: CallAudioSession, @unchecked Sendable {
    private let session: AVAudioSession
    private let notificationCenter: NotificationCenter
    private let log: Log
    /// Where the session's blocking calls run, one at a time, in the order they're asked for.
    private let queue = DispatchQueue(label: "call-audio-session", qos: .userInitiated)
    /// The observers of each event stream handed out, by the stream's number.
    private let observers = Mutex<(next: Int, byStream: [Int: Observers])>((0, [:]))

    /// Creates the session.
    ///
    /// - Parameters:
    ///   - session: The audio session; the app's shared one by default.
    ///   - notificationCenter: Where the session's notifications come; the default center by default.
    ///   - log: Where it writes, under "rtc.audio-session".
    public init(
        session: AVAudioSession = .sharedInstance(),
        notificationCenter: NotificationCenter = .default,
        log: Log = .disabled
    ) {
        self.session = session
        self.notificationCenter = notificationCenter
        var log = log
        log.category = "rtc.audio-session"
        self.log = log
    }

    deinit {
        let all = observers.withLock { observers in
            defer { observers.byStream = [:] }
            return Array(observers.byStream.values)
        }
        for stream in all {
            stream.remove(from: notificationCenter)
        }
    }

    /// Sets the category to play and record, in the configuration's mode, with its options and buffer duration.
    public func configure(_ configuration: AudioSessionConfiguration) async throws(RTCError) {
        let options: AVAudioSession.CategoryOptions = [
            configuration.allowsBluetoothHandsFree ? .allowBluetoothHFP : [],
            configuration.allowsBluetoothA2DP ? .allowBluetoothA2DP : []
        ]
        let mode: AVAudioSession.Mode = configuration.mode == .videoChat ? .videoChat : .voiceChat
        let seconds = Double(configuration.ioBufferDuration.components.seconds)
            + Double(configuration.ioBufferDuration.components.attoseconds) / 1e18
        try await perform("set up the session") { session in
            try session.setCategory(.playAndRecord, mode: mode, options: options)
            try session.setPreferredIOBufferDuration(seconds)
        }
        let modeName = configuration.mode == .videoChat ? "video" : "voice"
        log.debug("Set the session to play and record in \(public: modeName) chat")
    }

    /// Turns the session on, or off telling other apps they may play again.
    public func setActive(_ isActive: Bool) async throws(RTCError) {
        try await perform(isActive ? "turn the session on" : "turn the session off") { session in
            try session.setActive(isActive, options: isActive ? [] : .notifyOthersOnDeactivation)
        }
        log.debug("Turned the session \(public: isActive ? "on" : "off")")
    }

    /// Overrides the output to the speaker, or takes the override away.
    public func setSpeaker(_ isOn: Bool) async throws(RTCError) {
        let action = isOn ? "override the output to the speaker" : "take the output override away"
        try await perform(action) { session in
            try session.overrideOutputAudioPort(isOn ? .speaker : .none)
        }
        log.debug("The session's output is \(public: Self.route(of: session.currentRoute).logName)")
    }

    /// The devices that can carry the call's sound both ways now, by kind.
    public func availableInputs() async -> [AudioPort] {
        (session.availableInputs ?? []).map { Self.port($0.portType) }
    }

    /// Prefers the first connected device of kind `port` for the call's input, which takes its output with it, or
    /// leaves the choice to the system for nil. A device that goes in the moment between the check and the session's
    /// queue leaves the choice to the system too.
    public func setPreferredInput(_ port: AudioPort?) async throws(RTCError) {
        if let port, await !availableInputs().contains(port) {
            log.warning("No \(public: port.logName) device is connected to carry the call")
            throw .audioPortUnavailable
        }
        try await perform("prefer a device for the call") { session in
            let device = port.flatMap { port in session.availableInputs?.first { Self.port($0.portType) == port } }
            try session.setPreferredInput(device)
        }
        log.debug("The call's sound goes through the \(public: port?.logName ?? "device the system chooses")")
    }

    /// The current route, by the kinds of its devices.
    public func currentRoute() async -> AudioRoute {
        Self.route(of: session.currentRoute)
    }

    /// The session's interruptions, route changes and media services resets, from now on.
    public func events() async -> AsyncStream<AudioSessionEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: AudioSessionEvent.self)
        let session = UncheckedSession(session)
        let log = log
        let names = [
            AVAudioSession.interruptionNotification,
            AVAudioSession.routeChangeNotification,
            AVAudioSession.mediaServicesWereResetNotification
        ]
        let tokens = names.map { name in
            notificationCenter.addObserver(forName: name, object: nil, queue: nil) { note in
                guard let event = Self.event(from: note, session: session.value) else {
                    log.debug("Ignored a session notification of an unknown kind")
                    return
                }
                let level: LogLevel = event == .mediaServicesReset ? .warning : .debug
                log.write("The session reports \(public: event.logName)", at: level)
                continuation.yield(event)
            }
        }
        let number = observers.withLock { observers in
            observers.next += 1
            observers.byStream[observers.next] = Observers(tokens: tokens, continuation: continuation)
            return observers.next
        }
        continuation.onTermination = { [weak self] _ in
            self?.removeObservers(ofStream: number)
        }
        log.debug("Watching the session's events")
        return stream
    }

    /// The event a notification of the session's tells, or nil for one it doesn't know.
    static func event(from note: Notification, session: AVAudioSession) -> AudioSessionEvent? {
        let info = note.userInfo ?? [:]
        switch note.name {
        case AVAudioSession.interruptionNotification:
            let type = (info[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            let optionBits = info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: optionBits)
            switch type {
            case .began: return .interruptionBegan
            case .ended: return .interruptionEnded(shouldResume: options.contains(.shouldResume))
            default: return nil
            }
        case AVAudioSession.routeChangeNotification:
            let value = info[AVAudioSessionRouteChangeReasonKey] as? UInt
            let cause = reason(value.flatMap(AVAudioSession.RouteChangeReason.init))
            return .routeChanged(cause, route(of: session.currentRoute))
        case AVAudioSession.mediaServicesWereResetNotification:
            return .mediaServicesReset
        default:
            return nil
        }
    }

    private func removeObservers(ofStream number: Int) {
        let removed = observers.withLock { $0.byStream.removeValue(forKey: number) }
        removed?.remove(from: notificationCenter)
    }

    /// Runs `body` with the session on the session's queue, and waits for it without holding a cooperative thread.
    private func perform(
        _ action: String,
        _ body: @escaping @Sendable (AVAudioSession) throws -> Void
    ) async throws(RTCError) {
        let session = UncheckedSession(session)
        let result: Result<Void, NSError> = await withCheckedContinuation { continuation in
            queue.async {
                do {
                    try body(session.value)
                    continuation.resume(returning: .success(()))
                } catch {
                    continuation.resume(returning: .failure(error as NSError))
                }
            }
        }
        if case .failure(let error) = result {
            log.error("Couldn't \(public: action): \(error)")
            throw .audioSessionFailed(code: error.code)
        }
    }

    static func route(of description: AVAudioSessionRouteDescription) -> AudioRoute {
        AudioRoute(
            outputs: description.outputs.map { port($0.portType) },
            inputs: description.inputs.map { port($0.portType) }
        )
    }

    static func port(_ port: AVAudioSession.Port) -> AudioPort {
        let ports: [AVAudioSession.Port: AudioPort] = [
            .builtInReceiver: .receiver,
            .builtInSpeaker: .speaker,
            .builtInMic: .builtInMicrophone,
            .headphones: .wiredHeadset,
            .headsetMic: .wiredHeadset,
            .bluetoothHFP: .bluetoothHandsFree,
            .bluetoothA2DP: .bluetoothA2DP,
            .bluetoothLE: .bluetoothLowEnergy,
            .carAudio: .car,
            .airPlay: .airPlay,
            .usbAudio: .usb
        ]
        return ports[port] ?? .other
    }

    static func reason(_ reason: AVAudioSession.RouteChangeReason?) -> AudioSessionEvent.RouteChangeReason {
        switch reason {
        case .newDeviceAvailable: .newDeviceAvailable
        case .oldDeviceUnavailable: .oldDeviceUnavailable
        case .override: .override
        case .categoryChange: .categoryChange
        default: .other
        }
    }
}

/// A stream's notification observers, and the stream they feed. The center's tokens may be removed from any thread.
private struct Observers: @unchecked Sendable {
    let tokens: [any NSObjectProtocol]
    let continuation: AsyncStream<AudioSessionEvent>.Continuation

    /// Stops observing, and finishes the stream.
    func remove(from center: NotificationCenter) {
        for token in tokens {
            center.removeObserver(token)
        }
        continuation.finish()
    }
}

/// The audio session, carried into a notification's handler: AVAudioSession is safe to read from any thread.
private struct UncheckedSession: @unchecked Sendable {
    let value: AVAudioSession

    init(_ value: AVAudioSession) {
        self.value = value
    }
}
#endif
