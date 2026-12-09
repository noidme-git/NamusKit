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
/// - **The person's actions.** ``startCall(to:hasVideo:)``, ``answer()``, ``decline()``, ``end()``,
///   ``setMuted(_:)``, ``setSpeakerOn(_:)``, ``selectAudioRoute(_:)``, ``setCameraOn(_:)``, ``flipCamera()``,
///   ``addParticipant(_:)``, ``swapCalls()``, ``minimize()``, ``restore()``, ``close()`` and ``callAgain()``. What
///   the center does goes to it; the sound's route, the camera and adding people go to the app's
///   ``CallMediaControls``.
/// - **What the app hears.** ``reportRinging(_:)``, ``reportAudioRoute(_:available:)``, ``reportCameraOn(_:)``,
///   ``reportConnectionQuality(_:for:)`` and ``reportParticipant(_:for:in:)`` take what the app's signalling and
///   media say.
///
/// What the screen shows of a call comes from the center's stream of updates, never from what an action returns, so
/// it always matches the center, whichever screen or device made a change. An action that fails leaves a ``failure``
/// for the screen to tell the person; one that comes too late for its call, such as answering a call whose caller
/// just hung up, does nothing, as the screen already shows how the call ended.
///
/// When the call the screen shows ends, and no other is left, its end shows: a hang-up's briefly, and one that says
/// why the call didn't happen, such as "No answer", until the person closes it or calls again.
///
/// ```swift
/// @State private var model = CallScreenModel(
///     center: center,
///     directory: ContactParticipantDirectory(contacts: contacts) { CallHandle(handles.handle(for: $0.id)) },
///     media: PeerConnectionControls(connections: connections),
///     log: log
/// )
///
/// var body: some View {
///     content
///         .overlay { if model.presentation == .screen { CallScreen(model: model) } }
///         .task { model.start() }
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
    /// Where the call's sound goes, as the app last reported or the person last chose.
    public internal(set) var audioRoute: AudioRoute = .receiver
    /// The routes the call's sound can go to, as the app last reported: the earpiece and the speaker until it does.
    public internal(set) var availableAudioRoutes: [AudioRoute] = [.receiver, .speaker]
    /// Whether this device's camera is on.
    public internal(set) var isCameraOn = false
    /// Which camera a video call uses.
    public internal(set) var cameraPosition: CameraPosition = .front
    /// Whether the person minimized the screen, so the call shows as a bar or a tile.
    public internal(set) var isMinimized = false
    /// The latest action that didn't happen, until ``dismissFailure()``.
    public internal(set) var failure: CallScreenFailure?

    /// How the app shows the people its calls are with. Set a new one when a name or a picture changes: the screen shows
    /// it at once.
    public var directory: any ParticipantDirectory {
        didSet {
            refresh()
            log.debug("The people's names and pictures changed: the screen shows them")
        }
    }

    // MARK: Settings

    @ObservationIgnored let center: CallCenter
    @ObservationIgnored let media: any CallMediaControls
    @ObservationIgnored let controlPolicy: CallControlPolicy
    @ObservationIgnored let presentationPolicy: CallPresentationPolicy
    @ObservationIgnored let qualityPolicy: ConnectionQualityPolicy
    @ObservationIgnored let stopwatch: Stopwatch
    @ObservationIgnored let now: @Sendable () -> Date
    @ObservationIgnored let log: Log
    @ObservationIgnored let tasks = OwnedTasks<Job>()

    // MARK: State behind the screen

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
    /// Whether the model follows the center's updates.
    @ObservationIgnored var isFollowing = false

    /// The jobs the model runs tasks for.
    enum Job: Hashable, Sendable {
        /// Following the center's updates.
        case following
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
    }

    /// Creates a model. It follows no calls until ``start()``.
    ///
    /// - Parameters:
    ///   - center: The app's calls.
    ///   - directory: How the app shows the people its calls are with.
    ///   - media: What the app does for the screen's controls beyond the center: the sound's route, the camera, adding
    ///     people.
    ///   - controlPolicy: Which controls show when; one-to-one calls with video by default.
    ///   - presentationPolicy: How and when calls show; calls ringing in the app's own screen by default.
    ///   - qualityPolicy: How the connection's quality is read and settles; three readings to settle by default.
    ///   - clock: The clock "Still connecting…" and the end's display time are timed on. Tests pass one they move by
    ///     hand.
    ///   - now: The date a connected call without a connected date counts from.
    ///   - log: Where the model writes what it does, under "calls-ui.screen".
    public init(
        center: CallCenter,
        directory: some ParticipantDirectory,
        media: some CallMediaControls,
        controlPolicy: CallControlPolicy = CallControlPolicy(),
        presentationPolicy: CallPresentationPolicy = CallPresentationPolicy(),
        qualityPolicy: ConnectionQualityPolicy = ConnectionQualityPolicy(),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.center = center
        self.directory = directory
        self.media = media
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

    /// Starts following the center's calls: the screen shows those under way at once, and every change from then on.
    /// Starting a model that follows them already does nothing.
    public func start() {
        guard !isFollowing else {
            log.debug("Follows the calls already")
            return
        }
        isFollowing = true
        let updates = center.updates()
        liveCalls = center.calls
        let liveIDs = Set(liveCalls.map(\.id))
        for id in Set(connectingSince.keys).union(qualities.keys).union(addedParticipants.keys)
        where !liveIDs.contains(id) {
            forget(id)
        }
        tasks.run(.following, Task { [weak self] in
            for await call in updates {
                self?.apply(call)
            }
        })
        log.debug("Following the calls: \(liveCalls.count) under way")
        refresh()
    }

    /// Stops following the center's calls, and closes any call's end that shows. What shows of a live call stays as it
    /// was until ``start()``.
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
        if liveCalls.isEmpty, isCameraOn {
            isCameraOn = false
            log.debug("No call is left: the camera is off")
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
        if shown?.id != call?.id {
            if shown == nil || shown?.state == .incomingRinging {
                // A call ringing here takes the screen; with no call left, the next one starts full screen.
                isMinimized = false
            }
            if let shown {
                log.debug("Shows call \(redacted: shown.id), \(public: shown.state.logName)")
            } else {
                log.debug("Shows no call")
            }
        }
        let newStatus = shown.map(status(of:))
        let newParticipants = shown.map(participants(in:)) ?? []
        let newControls = shown.map { controlPolicy.controls(for: context(of: $0)) } ?? []
        let newWaitingCall = focus.waiting.map(waitingCall(for:))
        let newQuality = shown.flatMap { qualities[$0.id]?.shown }
        let newPresentation = presentationPolicy.presentation(of: shown, isMinimized: isMinimized)

        if call != shown {
            call = shown
        }
        if status != newStatus {
            status = newStatus
            if let shown, let newStatus {
                log.debug("Call \(redacted: shown.id) shows \(public: newStatus.logName)")
            }
        }
        if participants != newParticipants {
            participants = newParticipants
        }
        if controls != newControls {
            controls = newControls
        }
        if waitingCall != newWaitingCall {
            waitingCall = newWaitingCall
            if let newWaitingCall {
                log.debug("Call \(redacted: newWaitingCall.id) waits, \(public: newWaitingCall.status.logName)")
            }
        }
        if connectionQuality != newQuality {
            connectionQuality = newQuality
        }
        if presentation != newPresentation {
            presentation = newPresentation
            log.notice("The call shows as \(public: newPresentation.logName)")
        }
        if let shown, shown.state.isLive, newPresentation != .hidden {
            shownCallIDs.insert(shown.id)
        }
        scheduleStillConnecting(shown)
    }

    /// The status `call` shows.
    func status(of call: Call) -> CallStatus {
        CallStatus(
            call,
            isRingingRemotely: ringingRemotely.contains(call.id),
            isStillConnecting: isStillConnecting(call.id),
            now: now()
        )
    }

    /// Everyone else on `call`, in order.
    func participants(in call: Call) -> [CallParticipant] {
        let media = participantMedia[call.id] ?? [:]
        let firstMedia = media[call.handle] ?? ParticipantMedia()
        var participants = [participant(
            call.handle,
            summary: directory.summary(of: call.handle, displayName: call.displayName),
            media: firstMedia,
            isJoined: firstMedia.isJoined || call.connectedDate != nil
        )]
        for handle in addedParticipants[call.id] ?? [] {
            let handleMedia = media[handle] ?? ParticipantMedia()
            participants.append(participant(
                handle,
                summary: directory.summary(of: handle, displayName: nil),
                media: handleMedia,
                isJoined: handleMedia.isJoined
            ))
        }
        return participants
    }

    private func participant(
        _ handle: CallHandle,
        summary: ParticipantSummary,
        media: ParticipantMedia,
        isJoined: Bool
    ) -> CallParticipant {
        CallParticipant(
            id: handle,
            summary: summary,
            isJoined: isJoined,
            isMuted: media.isMuted,
            video: media.video,
            isSpeaking: media.isSpeaking
        )
    }

    /// The second call beside the one shown, as the screen offers it.
    func waitingCall(for call: Call) -> WaitingCall {
        WaitingCall(
            id: call.id,
            participant: directory.summary(of: call.handle, displayName: call.displayName),
            status: status(of: call)
        )
    }

    /// What the control policy decides by, for `call`.
    func context(of call: Call) -> CallControlPolicy.Context {
        CallControlPolicy.Context(
            state: call.state,
            hasVideo: call.hasVideo,
            isMuted: call.isMuted,
            audioRoute: audioRoute,
            isCameraOn: isCameraOn,
            participantCount: 1 + (addedParticipants[call.id]?.count ?? 0),
            ending: CallEnding(call)
        )
    }

    // MARK: Timing

    /// Notes when each call started connecting, and forgets it once the call is through.
    private func trackConnecting() {
        for call in liveCalls {
            switch call.state {
            case .connecting:
                if connectingSince[call.id] == nil {
                    connectingSince[call.id] = stopwatch.elapsed
                }
            case .held:
                break
            default:
                connectingSince[call.id] = nil
            }
        }
    }

    /// Whether the call has connected for longer than the policy's patience.
    func isStillConnecting(_ id: UUID) -> Bool {
        guard let since = connectingSince[id] else { return false }
        return stopwatch.elapsed - since >= presentationPolicy.stillConnectingAfter
    }

    /// Runs the timer that turns "Connecting…" into "Still connecting…" for the shown call, while it's needed.
    private func scheduleStillConnecting(_ shown: Call?) {
        guard let shown, shown.state == .connecting, let since = connectingSince[shown.id],
              !isStillConnecting(shown.id) else {
            if stillConnectingCallID != nil {
                stillConnectingCallID = nil
                tasks.cancel(.stillConnecting)
            }
            return
        }
        guard stillConnectingCallID != shown.id else { return }
        stillConnectingCallID = shown.id
        let deadline = since + presentationPolicy.stillConnectingAfter
        let id = shown.id
        tasks.run(.stillConnecting, Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            self?.stillConnectingDeadlinePassed(for: id)
        })
    }

    private func stillConnectingDeadlinePassed(for id: UUID) {
        guard stillConnectingCallID == id else { return }
        stillConnectingCallID = nil
        log.debug("Call \(redacted: id) is still connecting after \(presentationPolicy.stillConnectingAfter)")
        refresh()
    }

    /// Runs the timer that takes the end that shows away, for as long as the policy shows it; none when it stays
    /// until the person closes it.
    func scheduleEndClosing() {
        guard let ending, let callEnding = CallEnding(ending.call) else {
            tasks.cancel(.closingEnd)
            return
        }
        guard let duration = presentationPolicy.displayDuration(of: callEnding, isMinimized: isMinimized) else {
            tasks.cancel(.closingEnd)
            log.debug("The end of call \(redacted: ending.call.id) stays until it's closed")
            return
        }
        let deadline = ending.endedAt + duration
        let id = ending.call.id
        tasks.run(.closingEnd, Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            self?.endDisplayed(for: id)
        })
    }

    private func endDisplayed(for id: UUID) {
        guard ending?.call.id == id else { return }
        ending = nil
        log.debug("The end of call \(redacted: id) has shown its time: it goes")
        refresh()
    }
}
