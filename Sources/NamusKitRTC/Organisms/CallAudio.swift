import NamusKitCore

/// A call's audio session: set up and turned on as call audio starts, the sound on the speaker or not, and back after
/// an interruption, a lost device or a media services reset.
///
/// With CallKit, the system turns the session on and off: make it with ``Activation/bySystem`` and call
/// ``start(isVideo:)`` once the system says the session is active. Without it, ``Activation/byApp`` turns the session
/// on and off itself.
///
/// ```swift
/// let audio = CallAudio(session: SystemCallAudioSession(), activation: .bySystem, log: log)
/// Task { await audio.run() }  // follows interruptions and route changes
/// await audio.start(isVideo: false)
/// await audio.setSpeaker(true)
/// ```
///
/// It logs under "rtc.audio", naming devices only by kind, never by name.
public actor CallAudio {
    /// Who turns the audio session on and off.
    public enum Activation: Sendable, Hashable {
        /// The system does, as CallKit does for a call it shows.
        case bySystem
        /// The app does, where no system call screen manages the session.
        case byApp
    }

    /// Whether call audio has started and not stopped.
    public private(set) var isStarted = false
    /// Whether the session is on, as far as the call knows.
    public private(set) var isActive = false
    /// Whether the sound is on the speaker.
    public private(set) var isSpeakerOn = false
    /// Whether the call is a video call.
    public private(set) var isVideo = false

    private let session: any CallAudioSession
    private let activation: Activation
    private let configuration: AudioSessionConfiguration
    private let policy: Policy
    private let log: Log

    /// Creates a call's audio.
    ///
    /// - Parameters:
    ///   - session: The system's audio session, or a stand-in.
    ///   - activation: Who turns the session on and off.
    ///   - configuration: How the session is set up.
    ///   - policy: Where the sound goes as the call or its route changes.
    ///   - log: Where it writes, under "rtc.audio".
    public init(
        session: any CallAudioSession,
        activation: Activation,
        configuration: AudioSessionConfiguration = AudioSessionConfiguration(),
        policy: Policy = Policy(),
        log: Log = .disabled
    ) {
        self.session = session
        self.activation = activation
        self.configuration = configuration
        self.policy = policy
        var log = log
        log.category = "rtc.audio"
        self.log = log
    }

    /// Starts call audio: sets the session up, turns it on unless the system does, and puts a video call's sound on
    /// the speaker when it would play at the receiver.
    public func start(isVideo: Bool) async {
        self.isVideo = isVideo
        isStarted = true
        log.info("Call audio starts, video \(isVideo)")
        await setUp()
        guard isVideo else { return }
        let route = await session.currentRoute()
        if policy.turnsSpeakerOn(asVideoStartsOn: route, isSpeakerOn: isSpeakerOn) {
            log.notice("A video call's sound goes to the speaker, from \(public: route.logName)")
            await applySpeaker(true)
        }
    }

    /// Stops call audio: turns the session off unless the system does, and lets other apps play again.
    public func stop() async {
        guard isStarted else {
            log.debug("Call audio isn't on: nothing to stop")
            return
        }
        isStarted = false
        log.info("Call audio stops")
        if isSpeakerOn {
            await applySpeaker(false)
        }
        guard activation == .byApp, isActive else {
            isActive = false
            return
        }
        do {
            try await session.setActive(false)
            log.debug("Turned the audio session off")
        } catch {
            log.warning("Couldn't turn the audio session off: \(error)")
        }
        isActive = false
    }

    /// Puts the sound on the speaker, or back where the route has it.
    public func setSpeaker(_ isOn: Bool) async {
        guard isOn != isSpeakerOn else {
            log.debug("The speaker is \(public: isOn ? "on" : "off") already")
            return
        }
        log.info("The speaker turns \(public: isOn ? "on" : "off")")
        await applySpeaker(isOn)
    }

    /// The call became a video call, or a voice call: a video call's sound goes to the speaker when it plays at the
    /// receiver.
    public func setVideo(_ isVideo: Bool) async {
        guard isVideo != self.isVideo else { return }
        self.isVideo = isVideo
        log.info("Call audio is for a \(public: isVideo ? "video" : "voice") call")
        guard isVideo, isStarted else { return }
        let route = await session.currentRoute()
        if policy.turnsSpeakerOn(asVideoStartsOn: route, isSpeakerOn: isSpeakerOn) {
            log.notice("A video call's sound goes to the speaker, from \(public: route.logName)")
            await applySpeaker(true)
        }
    }

    /// Follows the session's events until the task is cancelled or the session stops sending them.
    public func run() async {
        for await event in await session.events() {
            await handle(event)
        }
    }

    /// Follows one of the session's events.
    public func handle(_ event: AudioSessionEvent) async {
        switch event {
        case .interruptionBegan:
            log.warning("Call audio was interrupted")
            isActive = false
        case .interruptionEnded(let shouldResume):
            guard isStarted else {
                log.debug("An interruption ended with no call audio on")
                return
            }
            guard policy.reactivates(afterInterruptionEndedWith: shouldResume) else {
                log.notice("Call audio stays off after the interruption: the system didn't say to resume")
                return
            }
            guard activation == .byApp else {
                log.debug("The system turns the audio session back on after the interruption")
                return
            }
            log.info("Call audio resumes after the interruption")
            await activate()
        case .routeChanged(let reason, let route):
            log.debug("The audio route changed for \(public: reason.logName) to \(public: route.logName)")
            isSpeakerOn = route.outputs.first == .speaker
            if isStarted, policy.turnsSpeakerOn(afterRouteChange: reason, to: route, isVideo: isVideo) {
                log.notice("The video call's sound goes to the speaker: its device went away")
                await applySpeaker(true)
            }
        case .mediaServicesReset:
            guard isStarted else {
                log.debug("Media services reset with no call audio on")
                return
            }
            log.warning("Media services reset: call audio is set up again")
            let wasSpeakerOn = isSpeakerOn
            isActive = false
            isSpeakerOn = false
            await setUp()
            if wasSpeakerOn {
                await applySpeaker(true)
            }
        }
    }

    private func setUp() async {
        do {
            try await session.configure(configuration)
            log.debug("Set the audio session up for a call")
        } catch {
            log.error("Couldn't set the audio session up: \(error)")
        }
        if activation == .byApp {
            await activate()
        } else {
            isActive = true
        }
    }

    private func activate() async {
        do {
            try await session.setActive(true)
            isActive = true
            log.debug("Turned the audio session on")
        } catch {
            log.error("Couldn't turn the audio session on: \(error)")
        }
    }

    private func applySpeaker(_ isOn: Bool) async {
        do {
            try await session.setSpeaker(isOn)
            isSpeakerOn = isOn
        } catch {
            log.warning("Couldn't turn the speaker \(public: isOn ? "on" : "off"): \(error)")
        }
    }
}
