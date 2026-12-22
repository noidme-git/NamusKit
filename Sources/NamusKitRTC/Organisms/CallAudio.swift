import NamusKitCore

/// A call's audio session: set up and turned on as call audio starts, the sound sent where the person chooses, and
/// back after an interruption, a lost device or a media services reset.
///
/// With CallKit, the system turns the session on and off: make it with ``Activation/bySystem`` and call
/// ``start(isVideo:)`` once the system says the session is active. Without it, ``Activation/byApp`` turns the session
/// on and off itself.
///
/// ```swift
/// let audio = CallAudio(session: SystemCallAudioSession(), activation: .bySystem, log: log)
/// Task { await audio.run() }  // follows interruptions and route changes
/// await audio.start(isVideo: false)
/// if await audio.availableOutputs().contains(.bluetoothHandsFree) {
///     try await audio.selectOutput(.bluetoothHandsFree)
/// }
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
    /// The open streams of ``routes()``, by number.
    private var routeReaders: [UInt64: AsyncStream<AudioRoute>.Continuation] = [:]
    private var lastReaderID: UInt64 = 0
    /// How many routes were handed to the readers, so a reader that joins as one is handed out isn't given an older one
    /// after it.
    private var publishedRoutes = 0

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

    deinit {
        for continuation in routeReaders.values {
            continuation.finish()
        }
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

    // MARK: Where the sound goes

    /// Where the call's sound can be sent now, by kind: the receiver and the speaker, each device connected that
    /// carries it both ways, such as a headset or a car, and the device it plays on now. A device without a receiver,
    /// such as an iPad, plays the receiver's sound on its speaker.
    public func availableOutputs() async -> [AudioPort] {
        Self.outputs(inputs: await session.availableInputs(), route: await session.currentRoute())
    }

    /// Sends the call's sound to `port`, one of the ``availableOutputs()``: the speaker, the receiver, or a device
    /// connected, which then records the call too. Choosing where it plays now does nothing.
    ///
    /// - Throws: ``RTCError/audioPortUnavailable`` when `port` isn't among them, as when headphones were unplugged a
    ///   moment before; the session's errors, after which the sound stays where it was.
    public func selectOutput(_ port: AudioPort) async throws(RTCError) {
        let inputs = await session.availableInputs()
        let route = await session.currentRoute()
        guard Self.outputs(inputs: inputs, route: route).contains(port) else {
            log.warning("The call's sound can't go to the \(public: port.logName): there's none")
            throw .audioPortUnavailable
        }
        guard route.outputs.first != port else {
            log.debug("The call's sound is on the \(public: port.logName) already")
            return
        }
        log.info("The call's sound goes to the \(public: port.logName)")
        switch port {
        case .speaker:
            try await turnSpeaker(true)
        case .receiver:
            try await prefer(.builtInMicrophone)
            try await turnSpeaker(false)
        case _ where inputs.contains(port):
            try await prefer(port)
            try await turnSpeaker(false)
        default:
            // A device that only plays, which the route had before the speaker took it.
            try await turnSpeaker(false)
        }
    }

    /// Where the call's sound goes: the route now, then each new one as the person or the system moves it, until the
    /// task reading the stream is cancelled or the call audio is released. A reader that falls behind gets the latest.
    public func routes() async -> AsyncStream<AudioRoute> {
        let (stream, continuation) = AsyncStream.makeStream(of: AudioRoute.self, bufferingPolicy: .bufferingNewest(1))
        lastReaderID &+= 1
        let id = lastReaderID
        routeReaders[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.routeReaderEnded(id) }
        }
        let published = publishedRoutes
        let route = await session.currentRoute()
        if publishedRoutes == published {
            continuation.yield(route)
        }
        log.debug("Started a stream of the audio route: \(routeReaders.count) open")
        return stream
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
            publish(route)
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

    /// Moves the speaker as a policy says, leaving it as it was when the session refuses.
    private func applySpeaker(_ isOn: Bool) async {
        try? await turnSpeaker(isOn)
    }

    /// Turns the speaker on or off, unless it is already, and hands the readers the new route.
    private func turnSpeaker(_ isOn: Bool) async throws(RTCError) {
        guard isOn != isSpeakerOn else { return }
        do {
            try await session.setSpeaker(isOn)
        } catch {
            log.warning("Couldn't turn the speaker \(public: isOn ? "on" : "off"): \(error)")
            throw error
        }
        isSpeakerOn = isOn
        publish(await session.currentRoute())
    }

    /// Has the call go both ways through the device of kind `port`, and hands the readers the new route.
    private func prefer(_ port: AudioPort) async throws(RTCError) {
        do {
            try await session.setPreferredInput(port)
        } catch {
            log.warning("Couldn't have the call go through the \(public: port.logName): \(error)")
            throw error
        }
        publish(await session.currentRoute())
    }

    /// Hands `route` to every reader of ``routes()``.
    private func publish(_ route: AudioRoute) {
        publishedRoutes += 1
        for continuation in routeReaders.values {
            continuation.yield(route)
        }
    }

    private func routeReaderEnded(_ id: UInt64) {
        guard routeReaders.removeValue(forKey: id) != nil else { return }
        log.debug("A stream of the audio route ended: \(routeReaders.count) open")
    }

    /// The ports a call's sound can be sent to, given the devices that can carry it both ways and the route it has.
    static func outputs(inputs: [AudioPort], route: AudioRoute) -> [AudioPort] {
        var outputs: [AudioPort] = inputs.contains(.builtInMicrophone) ? [.receiver, .speaker] : [.speaker]
        for port in inputs + route.outputs.prefix(1) where port != .builtInMicrophone && !outputs.contains(port) {
            outputs.append(port)
        }
        return outputs
    }
}
