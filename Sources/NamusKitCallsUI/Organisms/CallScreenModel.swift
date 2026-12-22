import Foundation
import NamusKitCalls
import NamusKitCore
import Observation

/// The brain of a call screen: which call it shows and how, what it says, who's on it, which controls it offers, and
/// every action people take on it, over a NamusKitCalls `CallCenter`.
///
/// The model draws nothing. It follows the center's calls and turns the one the person is on into plain values for a
/// call screen's views, and carries out what the views ask:
///
/// - **What shows.** ``presentation`` says whether the full screen, a bar, a floating tile or nothing shows, by the
///   ``CallPresentationPolicy``. ``call`` is the call it's for; ``status`` what the screen says under the name, or the
///   time a call that's through counts from; ``participants`` who else is on it, named by the ``directory``;
///   ``controls`` its buttons, by the ``CallControlPolicy``; ``waitingCall`` a second call ringing or on hold beside
///   it; and ``connectionQuality`` how the connection holds, settled by the ``ConnectionQualityPolicy``.
/// - **The person's actions.** ``startCall(to:hasVideo:)``, ``answer(withCamera:)``, ``decline()``, ``end()``,
///   ``setMuted(_:)``, ``setSpeakerOn(_:)``, ``selectAudioOutput(_:)``, ``setCameraOn(_:)``, ``flipCamera()``,
///   ``addParticipant(_:)``, ``swapCalls()``, ``minimize()``, ``restore()``, ``close()`` and ``callAgain()``. What
///   the center does goes to it; the sound's output, the camera and adding people to NamusKitCalls' `CallMediaService`.
/// - **What the app hears.** ``reportRinging(_:)``, ``reportCameraOn(_:for:)``, ``reportConnectionQuality(_:for:)``
///   and ``reportParticipant(_:for:in:)`` take what the app's signalling and media say. Where the sound plays, and
///   where else it can go, the model hears from the `CallMediaService` itself.
///
/// What the screen shows of a call comes from the center's stream of updates, never from what an action returns, so
/// it always matches the center, whichever screen or device made a change. An action that fails leaves a ``failure``
/// for the screen to tell the person; one that comes too late for its call, such as answering a call whose caller
/// just hung up, does nothing, as the screen already shows how the call ended. An action that waits on the app's
/// media keeps what it did only if its call is still live when the wait is over, and a second tap on a control whose
/// first is still under way, such as flipping the camera twice while it turns, is ignored.
///
/// When the call the screen shows ends, and no other is left, its end shows: a hang-up's briefly, and one that says
/// why the call didn't happen, such as "No answer", until the person closes it or calls again.
///
/// ```swift
/// @State private var model = CallScreenModel(
///     center: center,
///     directory: ContactParticipantDirectory(contacts: contacts) { CallHandle(handles.handle(for: $0.id)) },
///     service: media, // the app's CallMediaService, such as NamusKitCallsRTC's PeerCallMedia
///     log: log
/// )
///
/// var body: some View {
///     content
///         .overlay { if model.presentation == .fullScreen { CallScreen(model: model) } }
///         .task { await model.start() }
/// }
/// ```
///
/// Give it the app's NamusKitCore `Log` to see what happens: it writes each action, what it decided and what it was
/// told under "calls-ui.screen", with calls and people only as redacted identifiers, and never a name.
@MainActor
@Observable
public final class CallScreenModel {
    // MARK: What the screen shows

    /// The call the screen is for: the one the person is on or placing, else one ringing here, else one on hold; or,
    /// while its end shows, the call that just ended. Nil when there's none.
    public internal(set) var call: Call?
    /// What the screen says about ``call`` under the name; nil when there's no call.
    public internal(set) var status: CallStatus?
    /// Everyone else on ``call``: the person the call is with, then anyone added, in the order they were.
    public internal(set) var participants: [CallParticipant] = []
    /// The buttons the screen shows for ``call``, in order.
    public internal(set) var controls: [CallControlItem] = []
    /// How the app shows the call now.
    public internal(set) var presentation: CallPresentation = .hidden
    /// A second call beside ``call``: one ringing here during it, or one on hold.
    public internal(set) var waitingCall: WaitingCall?
    /// How well ``call``'s connection holds; nil until the app reports on it.
    public internal(set) var connectionQuality: ConnectionQuality?
    /// Where the call's sound plays, as the app's media last reported or the person last chose.
    public internal(set) var audioOutput: AudioOutput = .receiver
    /// Where the call's sound can go, as the app's media last reported: the earpiece and the speaker until it does.
    public internal(set) var availableAudioOutputs: [AudioOutput] = [.receiver, .speaker]
    /// Whether this device's camera is on in ``call``. The camera belongs to the call it was turned on in: it's off
    /// in any other, and goes off with its call's end.
    public var isCameraOn: Bool {
        guard let cameraCallID else { return false }
        return cameraCallID == call?.id
    }
    /// Which camera a video call uses.
    public internal(set) var cameraPosition: CameraPosition = .front
    /// Whether the person minimized the screen, so the call shows as a bar or a tile.
    public internal(set) var isMinimized = false
    /// The latest action that didn't happen, until ``dismissFailure()``.
    public internal(set) var failure: CallScreenFailure?

    /// How the app shows the people its calls are with. Set a new one when a name or a picture changes: the screen
    /// shows it at once.
    public var directory: any ParticipantDirectory {
        didSet {
            refresh()
            log.debug("The people's names and pictures changed: the screen shows them")
        }
    }

    // MARK: Settings

    @ObservationIgnored let center: CallCenter
    @ObservationIgnored let service: any CallMediaService
    @ObservationIgnored let controlPolicy: CallControlPolicy
    @ObservationIgnored let presentationPolicy: CallPresentationPolicy
    @ObservationIgnored let qualityPolicy: ConnectionQualityPolicy
    @ObservationIgnored let stopwatch: Stopwatch
    @ObservationIgnored let now: @Sendable () -> Date
    @ObservationIgnored let log: Log
    @ObservationIgnored let tasks = OwnedTasks<Job>()

    // MARK: State behind the screen

    /// The live call this device's camera is on in; nil while it's off.
    var cameraCallID: UUID?
    /// Where the sound went before it moved to the speaker, for taking it off the speaker; nil when unknown.
    @ObservationIgnored var outputBeforeSpeaker: AudioOutput?
    /// The controls whose action waits on the app's media now, each in its call: a second tap on one in the same call
    /// is ignored until the first is done.
    @ObservationIgnored var controlsInFlight: Set<ControlAction> = []

    /// The live calls, oldest first, as the center's updates have said so far.
    @ObservationIgnored var liveCalls: [Call] = []
    /// The call whose end shows, and when it ended, as the stopwatch read; nil while no end shows.
    @ObservationIgnored var ending: Ending?
    /// The live calls the app has shown, full screen or minimized: only their ends show.
    @ObservationIgnored var shownCallIDs: Set<UUID> = []
    /// The calls of this device that the other side said ring there.
    @ObservationIgnored var ringingRemotely: Set<UUID> = []
    /// When each call started connecting, as the stopwatch read.
    @ObservationIgnored var connectingSince: [UUID: Duration] = [:]
    /// The call the still-connecting timer runs for; nil while none runs.
    @ObservationIgnored var stillConnectingCallID: UUID?
    /// The people asked or come to join each call besides the person it's with, in order.
    @ObservationIgnored var addedParticipants: [UUID: [CallHandle]] = [:]
    /// What each person's media does, by call.
    @ObservationIgnored var participantMedia: [UUID: [CallHandle: ParticipantMedia]] = [:]
    /// Each call's connection quality, as it settles.
    @ObservationIgnored var qualities: [UUID: QualitySettling] = [:]
    /// The call ringing here that the screen last knew of, so a new one takes the screen back once.
    @ObservationIgnored var ringingHereID: UUID?
    /// Whether the model follows the center's updates.
    @ObservationIgnored var isFollowing = false

    /// The jobs the model runs tasks for.
    enum Job: Hashable, Sendable {
        /// Following the center's updates.
        case following
        /// Following where the media service says the sound plays.
        case audioOutputs
        /// Waiting until the shown call has connected long enough to be still connecting.
        case stillConnecting
        /// Waiting until a call's end has shown long enough.
        case closingEnd
    }

    /// A call whose end shows.
    struct Ending {
        /// The call, ended.
        var call: Call
        /// When it ended, as the stopwatch read.
        var endedAt: Duration
    }

    /// What someone's media does in a call, as the app reported it.
    struct ParticipantMedia: Hashable {
        var isJoined = false
        var isMuted = false
        var video: CallParticipant.Video = .off
        var isSpeaking = false

        /// Takes what the app reported; leaving changes nothing here, as it takes the person off the call.
        mutating func apply(_ change: CallParticipant.Change) {
            switch change {
            case .joined: isJoined = true
            case .left: break
            case .muted(let isMuted): self.isMuted = isMuted
            case .video(let video): self.video = video
            case .speaking(let isSpeaking): self.isSpeaking = isSpeaking
            }
        }
    }

    /// Creates a model. It follows no calls until ``start()``.
    ///
    /// - Parameters:
    ///   - center: The app's calls.
    ///   - directory: How the app shows the people its calls are with.
    ///   - service: What the app's media does for the screen's controls beyond the center: where the sound plays, the
    ///     camera, adding people. The model follows where it says the sound plays from ``start()`` to ``stop()``.
    ///   - controlPolicy: Which controls show when; voice calls of two by default.
    ///   - presentationPolicy: How and when calls show; calls ringing in the app's own screen by default.
    ///   - qualityPolicy: How the connection's quality is read and settles; three readings to settle by default.
    ///   - clock: The clock "Still connecting…" and the end's display time are timed on. Tests pass one they move by
    ///     hand.
    ///   - now: The date a connected call without a connected date counts from.
    ///   - log: Where the model writes what it does, under "calls-ui.screen".
    public init(
        center: CallCenter,
        directory: some ParticipantDirectory,
        service: some CallMediaService,
        controlPolicy: CallControlPolicy = CallControlPolicy(),
        presentationPolicy: CallPresentationPolicy = CallPresentationPolicy(),
        qualityPolicy: ConnectionQualityPolicy = ConnectionQualityPolicy(),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.center = center
        self.directory = directory
        self.service = service
        self.controlPolicy = controlPolicy
        self.presentationPolicy = presentationPolicy
        self.qualityPolicy = qualityPolicy
        stopwatch = Stopwatch(clock)
        self.now = now
        var log = log
        log.category = "calls-ui.screen"
        self.log = log
    }

    // MARK: Following the calls

    /// Starts following the center's calls and where the sound plays: the screen shows the calls under way at once,
    /// and every change from then on. Starting a model that follows them already does nothing.
    ///
    /// What the model kept about calls that ended while it was stopped goes.
    public func start() async {
        guard !isFollowing else {
            log.debug("Follows the calls already")
            return
        }
        isFollowing = true
        let updates = center.updates()
        liveCalls = center.calls
        forgetCalls(except: Set(liveCalls.map(\.id)))
        tasks.follow(.following, updates, log: log) { [weak self] call in
            self?.apply(call)
        }
        log.debug("Following the calls: \(liveCalls.count) under way")
        refresh()
        await followAudioOutputs()
    }

    /// Stops following the center's calls, and closes any call's end that shows. What shows of a live call stays as it
    /// was until ``start()``: no change the center makes from now on reaches the screen, even one already on its way.
    public func stop() {
        guard isFollowing else { return }
        isFollowing = false
        tasks.cancelAll()
        stillConnectingCallID = nil
        ending = nil
        log.debug("Stopped following the calls")
        refresh()
    }

    /// Takes one of the center's updates.
    func apply(_ update: Call) {
        guard case .ended = update.state else {
            if let index = liveCalls.firstIndex(where: { $0.id == update.id }) {
                liveCalls[index] = update
            } else if update.state.isLive {
                liveCalls.append(update)
            }
            refresh()
            return
        }
        let wasShown = call?.id == update.id && shownCallIDs.contains(update.id)
        let wasLive = liveCalls.contains { $0.id == update.id }
        liveCalls.removeAll { $0.id == update.id }
        forget(update.id)
        guard wasLive else {
            log.debug("Call \(redacted: update.id) ended before the screen had it: \(public: update.state.logName)")
            return
        }
        if wasShown, CallPresentationPolicy.focus(liveCalls).shown == nil {
            ending = Ending(call: update, endedAt: stopwatch.elapsed)
            log.debug("Shows the end of call \(redacted: update.id): \(public: update.state.logName)")
            scheduleEndClosing()
        }
        refresh()
    }

    /// Forgets what the model kept about a call that's gone.
    func forget(_ id: UUID) {
        if cameraCallID == id {
            cameraCallID = nil
            log.debug("Call \(redacted: id) is over: the camera is off")
        }
        shownCallIDs.remove(id)
        ringingRemotely.remove(id)
        connectingSince[id] = nil
        addedParticipants[id] = nil
        participantMedia[id] = nil
        qualities[id] = nil
        if stillConnectingCallID == id {
            stillConnectingCallID = nil
            tasks.cancel(.stillConnecting)
        }
    }

    /// Forgets what the model kept about every call but those in `liveIDs`, as when it starts following again after
    /// calls ended while it was stopped.
    private func forgetCalls(except liveIDs: Set<UUID>) {
        var kept = shownCallIDs.union(ringingRemotely)
        kept.formUnion(connectingSince.keys)
        kept.formUnion(addedParticipants.keys)
        kept.formUnion(participantMedia.keys)
        kept.formUnion(qualities.keys)
        if let cameraCallID {
            kept.insert(cameraCallID)
        }
        let gone = kept.subtracting(liveIDs)
        guard !gone.isEmpty else { return }
        for id in gone {
            forget(id)
        }
        log.debug("Forgot \(gone.count) calls that ended while the screen was stopped")
    }

    // MARK: What the screen shows

    /// Works out everything the screen shows from the live calls, the end that shows, and this device's media,
    /// changing only what changed.
    func refresh() {
        let focus = CallPresentationPolicy.focus(liveCalls)
        if focus.shown != nil, let replaced = ending {
            ending = nil
            tasks.cancel(.closingEnd)
            log.debug("A call under way replaces the end of call \(redacted: replaced.call.id)")
        }
        trackConnecting()
        let shown = focus.shown ?? ending?.call
        updateMinimized(showing: shown)
        if shown?.id != call?.id {
            if let shown {
                log.debug("Shows call \(redacted: shown.id), \(public: shown.state.logName)")
            } else {
                log.debug("Shows no call")
            }
        }
        if call != shown {
            call = shown
        }
        show(shown, waiting: focus.waiting)
        let newPresentation = presentationPolicy.presentation(of: shown, isMinimized: isMinimized)
        if presentation != newPresentation {
            presentation = newPresentation
            log.notice("The call shows as \(public: newPresentation.logName)")
        }
        if let shown, shown.state.isLive, newPresentation != .hidden {
            shownCallIDs.insert(shown.id)
        }
        scheduleStillConnecting(shown)
    }

    /// Brings the full screen back for a call that starts ringing here, shown or waiting, unless it rings on the
    /// system's screen; and for the next call, once no call is left.
    private func updateMinimized(showing shown: Call?) {
        let ringingHere = liveCalls.first { $0.state == .incomingRinging }
        if ringingHere?.id != ringingHereID {
            ringingHereID = ringingHere?.id
            if ringingHere != nil, isMinimized, !presentationPolicy.ringsOnSystemScreen {
                isMinimized = false
                log.debug("A call rings here: the call screen comes back")
            }
        }
        if shown == nil {
            isMinimized = false
        }
    }

    /// Sets what the screen shows of `shown` and of the call waiting beside it, changing only what changed.
    private func show(_ shown: Call?, waiting: Call?) {
        let newStatus = shown.map(status(of:))
        if status != newStatus {
            status = newStatus
            if let shown, let newStatus {
                log.debug("Call \(redacted: shown.id) shows \(public: newStatus.logName)")
            }
        }
        let newParticipants = shown.map(participants(in:)) ?? []
        if participants != newParticipants {
            participants = newParticipants
        }
        let newControls = shown.map { controlPolicy.controls(for: context(of: $0)) } ?? []
        if controls != newControls {
            controls = newControls
        }
        let newWaitingCall = waiting.map(waitingCall(for:))
        if waitingCall != newWaitingCall {
            waitingCall = newWaitingCall
            if let newWaitingCall {
                log.debug("Call \(redacted: newWaitingCall.id) waits, \(public: newWaitingCall.status.logName)")
            }
        }
        let newQuality = shown.flatMap { qualities[$0.id]?.shown }
        if connectionQuality != newQuality {
            connectionQuality = newQuality
        }
    }
}
