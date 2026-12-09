#if os(iOS)
import AVFAudio
import Foundation
import Synchronization

/// The system's audio session for calls, through AVAudioSession: play and record, in voice or video chat mode, with
/// Bluetooth allowed, and its interruptions, route changes and media services resets as events.
///
/// A WebRTC build that wraps the audio session in its own type, to lock it while its audio unit runs, can stand in for
/// this one by implementing ``CallAudioSession`` over that type.
///
/// AVAudioSession is safe to use from any thread, which is what lets this type be shared between tasks.
public final class SystemCallAudioSession: CallAudioSession, @unchecked Sendable {
    private let session: AVAudioSession
    private let notificationCenter: NotificationCenter
    /// The observers of each event stream handed out, by the stream's number.
    private let observers = Mutex<(next: Int, byStream: [Int: Observers])>((0, [:]))

    /// Creates the session.
    ///
    /// - Parameters:
    ///   - session: The audio session; the app's shared one by default.
    ///   - notificationCenter: Where the session's notifications come; the default center by default.
    public init(session: AVAudioSession = .sharedInstance(), notificationCenter: NotificationCenter = .default) {
        self.session = session
        self.notificationCenter = notificationCenter
    }

    deinit {
        let all = observers.withLock { Observers(tokens: $0.byStream.values.flatMap(\.tokens)) }
        for observer in all.tokens {
            notificationCenter.removeObserver(observer)
        }
    }

    /// Sets the category to play and record, in the configuration's mode, with its options and buffer duration.
    public func configure(_ configuration: AudioSessionConfiguration) async throws(RTCError) {
        var options: AVAudioSession.CategoryOptions = []
        if configuration.allowsBluetooth {
            options.insert(.allowBluetoothHFP)
        }
        if configuration.allowsBluetoothHighQuality {
            options.insert(.allowBluetoothA2DP)
        }
        let mode: AVAudioSession.Mode = configuration.mode == .videoChat ? .videoChat : .voiceChat
        let seconds = Double(configuration.ioBufferDuration.components.seconds)
            + Double(configuration.ioBufferDuration.components.attoseconds) / 1e18
        try perform {
            try session.setCategory(.playAndRecord, mode: mode, options: options)
            try session.setPreferredIOBufferDuration(seconds)
        }
    }

    /// Turns the session on, or off telling other apps they may play again.
    public func setActive(_ isActive: Bool) async throws(RTCError) {
        try perform {
            try session.setActive(isActive, options: isActive ? [] : .notifyOthersOnDeactivation)
        }
    }

    /// Overrides the output to the speaker, or takes the override away.
    public func setSpeaker(_ isOn: Bool) async throws(RTCError) {
        try perform {
            try session.overrideOutputAudioPort(isOn ? .speaker : .none)
        }
    }

    /// The current route, by the kinds of its devices.
    public func currentRoute() async -> AudioRoute {
        Self.route(of: session.currentRoute)
    }

    /// The session's interruptions, route changes and media services resets, from now on.
    public func events() async -> AsyncStream<AudioSessionEvent> {
        let (stream, continuation) = AsyncStream.makeStream(of: AudioSessionEvent.self)
        let session = UncheckedSession(session)
        let interruption = notificationCenter.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: nil
        ) { note in
            let info = note.userInfo ?? [:]
            let type = (info[AVAudioSessionInterruptionTypeKey] as? UInt).flatMap(AVAudioSession.InterruptionType.init)
            let options = AVAudioSession.InterruptionOptions(rawValue: info[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
            switch type {
            case .began: continuation.yield(.interruptionBegan)
            case .ended: continuation.yield(.interruptionEnded(shouldResume: options.contains(.shouldResume)))
            default: break
            }
        }
        let routeChange = notificationCenter.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: nil
        ) { note in
            let value = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            let reason = value.flatMap(AVAudioSession.RouteChangeReason.init)
            continuation.yield(.routeChanged(Self.reason(reason), Self.route(of: session.value.currentRoute)))
        }
        let reset = notificationCenter.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: nil,
            queue: nil
        ) { _ in
            continuation.yield(.mediaServicesReset)
        }
        let number = observers.withLock { observers in
            observers.next += 1
            observers.byStream[observers.next] = Observers(tokens: [interruption, routeChange, reset])
            return observers.next
        }
        continuation.onTermination = { [weak self] _ in
            self?.removeObservers(ofStream: number)
        }
        return stream
    }

    private func removeObservers(ofStream number: Int) {
        let removed = observers.withLock { $0.byStream.removeValue(forKey: number) }
        for observer in removed?.tokens ?? [] {
            notificationCenter.removeObserver(observer)
        }
    }

    private func perform(_ body: () throws -> Void) throws(RTCError) {
        do {
            try body()
        } catch {
            throw .audioSessionFailed(code: (error as NSError).code)
        }
    }

    static func route(of description: AVAudioSessionRouteDescription) -> AudioRoute {
        AudioRoute(outputs: description.outputs.map { port($0.portType) }, inputs: description.inputs.map { port($0.portType) })
    }

    static func port(_ port: AVAudioSession.Port) -> AudioPort {
        switch port {
        case .builtInReceiver: .receiver
        case .builtInSpeaker: .speaker
        case .builtInMic: .builtInMicrophone
        case .headphones, .headsetMic: .wiredHeadset
        case .bluetoothHFP: .bluetoothHandsFree
        case .bluetoothA2DP: .bluetoothHighQuality
        case .bluetoothLE: .bluetoothLowEnergy
        case .carAudio: .car
        case .airPlay: .airPlay
        case .usbAudio: .usb
        default: .other
        }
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

/// A stream's notification observers. The center's tokens may be removed from any thread.
private struct Observers: @unchecked Sendable {
    let tokens: [any NSObjectProtocol]
}

/// The audio session, carried into a notification's handler: AVAudioSession is safe to read from any thread.
private struct UncheckedSession: @unchecked Sendable {
    let value: AVAudioSession

    init(_ value: AVAudioSession) {
        self.value = value
    }
}
#endif
