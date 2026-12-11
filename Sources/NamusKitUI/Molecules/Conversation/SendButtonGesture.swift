import NamusKitCore
import SwiftUI

/// The rules of a send button's press and slide, from the moment a finger goes down until it lifts or the system takes
/// it, kept as a value so the tests drive it with the moments and movements a touch makes. It tracks the touch apart
/// from the recording: the touch that locks a recording lifts with nothing more, and only a new touch sends it. Pure
/// value code: it writes nothing to the log.
struct SendButtonGesture: Equatable {
    /// What a touch asks the button to do.
    enum Output: Hashable, Sendable {
        /// Send the draft.
        case send
        /// Save the item being edited.
        case save
        /// Ask when to send the draft.
        case schedule
        /// A press on Send or Save ended without doing anything: the finger slid off, or the system took the touch.
        case pressAbandoned
        /// Start a recording.
        case recordStarted
        /// Lock the recording.
        case recordLocked
        /// Send the recording.
        case recordFinished
        /// Throw the recording away.
        case recordCancelled(SendButton.CancelReason)

        /// What the app's recorder is told; nil for a draft's send, save, send later or an abandoned press.
        var recordingEvent: SendButton.RecordingEvent? {
            switch self {
            case .recordStarted: .started
            case .recordLocked: .locked
            case .recordFinished: .finished
            case .recordCancelled(let reason): .cancelled(reason)
            case .send, .save, .schedule, .pressAbandoned: nil
            }
        }
    }

    /// Where the button is.
    enum Phase: Equatable {
        /// Untouched.
        case idle
        /// A finger is down in send or save mode, since a moment.
        case pressing(since: Date)
        /// A finger holds a recording that started at a moment.
        case recording(since: Date)
        /// A recording goes on without the finger.
        case locked
        /// A new finger is down on a locked recording, to send it.
        case lockedPressing
        /// The recording was thrown away by a slide; the finger is still down.
        case cancelled
    }

    /// How far a finger slides towards the leading edge to cancel a recording: twice the minimum tap size.
    static let cancelDistance = HitArea.minimumSize * 2
    /// How far a finger slides up to lock a recording: one and a half times the minimum tap size.
    static let lockDistance = HitArea.minimumSize * 1.5
    /// How far outside the button a finger may lift and still send or save: the minimum tap size, as a system button
    /// allows.
    static let releaseMargin = HitArea.minimumSize

    /// Where the button is.
    private(set) var phase = Phase.idle
    /// Whether a finger is down, from the first change of a touch until it lifts or the system takes it.
    private(set) var isTouching = false
    /// How many recordings have started, so a haptic plays for each.
    private(set) var recordingCount = 0
    /// How many recordings were thrown away, so a haptic plays for each.
    private(set) var cancelCount = 0

    /// Whether the button shows as pressed.
    var isPressed: Bool {
        switch phase {
        case .pressing, .recording, .lockedPressing, .cancelled: true
        case .idle, .locked: false
        }
    }

    /// Whether a finger that lifts at `location`, in the button's own space, lifts over a button of `size`, or within
    /// ``releaseMargin`` of it.
    static func isInside(_ location: CGPoint, size: CGSize) -> Bool {
        CGRect(origin: .zero, size: size).insetBy(dx: -releaseMargin, dy: -releaseMargin).contains(location)
    }

    /// A new finger went down at `date` on a button in `mode`: a recording starts at once in record mode, and a finger
    /// on a locked recording gets ready to send it.
    mutating func pressed(at date: Date, mode: SendButton.Mode) -> [Output] {
        guard !isTouching else { return [] }
        isTouching = true
        switch (phase, mode) {
        case (.locked, _):
            phase = .lockedPressing
            return []
        case (.idle, .record):
            return apply([.recordStarted], at: date)
        case (.idle, .send), (.idle, .save):
            phase = .pressing(since: date)
            return []
        default:
            return []
        }
    }

    /// The finger moved `translation` from where it went down, in `layoutDirection`: a held recording is cancelled
    /// once it slides ``cancelDistance`` towards the leading edge, or locked once it slides ``lockDistance`` up.
    mutating func moved(by translation: CGSize, layoutDirection: LayoutDirection) -> [Output] {
        guard isTouching, case .recording = phase else { return [] }
        let towardsLeading = layoutDirection == .rightToLeft ? translation.width : -translation.width
        if towardsLeading >= Self.cancelDistance {
            return apply([.recordCancelled(.slid)])
        }
        if -translation.height >= Self.lockDistance {
            return apply([.recordLocked])
        }
        return []
    }

    /// The finger lifted at `date`, over the button or off it (`isInside`): a tap sends or saves, and one that slid off
    /// does nothing; Send held for the tokens' schedule hold asks to send later where the app can; a held recording is
    /// sent, or cancelled under the tokens' shortest recording; the touch that locked a recording lifts with nothing
    /// more, and a new tap on it sends it.
    mutating func released(
        at date: Date,
        isInside: Bool = true,
        mode: SendButton.Mode,
        canSchedule: Bool,
        tokens: SendButtonTokens = SendButtonTokens()
    ) -> [Output] {
        guard isTouching else { return [] }
        isTouching = false
        switch phase {
        case .pressing(let since):
            phase = .idle
            guard isInside else { return [.pressAbandoned] }
            if mode == .save {
                return [.save]
            }
            let isHeld = date.timeIntervalSince(since) >= tokens.resolvedScheduleHold
            return isHeld && canSchedule ? [.schedule] : [.send]
        case .recording(let since):
            let isTooShort = date.timeIntervalSince(since) < tokens.resolvedShortestRecording
            return apply([isTooShort ? .recordCancelled(.tooShort) : .recordFinished])
        case .lockedPressing:
            return apply([.recordFinished])
        case .cancelled:
            phase = .idle
            return []
        case .idle, .locked:
            return []
        }
    }

    /// The system took the touch without it lifting, as an alert, a call, Control Centre or a sheet does: a held
    /// recording is cancelled, so the app never records with nothing holding it; a press on Send or Save is
    /// abandoned; a finger on a locked recording leaves it locked. The next touch starts afresh.
    mutating func touchCancelled() -> [Output] {
        guard isTouching else { return [] }
        isTouching = false
        switch phase {
        case .pressing:
            phase = .idle
            return [.pressAbandoned]
        case .recording:
            return apply([.recordCancelled(.system)])
        case .lockedPressing:
            phase = .locked
            return []
        case .cancelled:
            phase = .idle
            return []
        case .idle, .locked:
            return []
        }
    }

    /// Moves the button on as `outputs` say, as an accessibility action asks without a touch, a recording starting
    /// at `date`; returns them.
    @discardableResult
    mutating func apply(_ outputs: [Output], at date: Date = .now) -> [Output] {
        for output in outputs {
            switch output {
            case .recordStarted:
                recordingCount += 1
                phase = .recording(since: date)
            case .recordLocked:
                phase = .locked
            case .recordFinished:
                phase = .idle
            case .recordCancelled(let reason):
                cancelCount += 1
                phase = reason == .slid && isTouching ? .cancelled : .idle
            case .send, .save, .schedule, .pressAbandoned:
                phase = .idle
            }
        }
        return outputs
    }
}

/// What a send button shows for its mode and where it is, and what VoiceOver hears of it: pure value code, which writes
/// nothing to the log.
struct SendButtonLook: Equatable {
    /// The button's name, which VoiceOver reads and Voice Control answers to.
    let name: LocalizedStringResource
    /// Its symbol.
    let systemImage: String
    /// The tone it's filled in: the tokens', or danger's while a recording is held.
    let tone: Tone
    /// The phase it's in.
    let phase: SendButtonGesture.Phase
    /// Its mode.
    let mode: SendButton.Mode

    /// The look of a button in `mode` at `phase`, filled in `tone`.
    init(mode: SendButton.Mode, phase: SendButtonGesture.Phase, tone: Tone) {
        self.mode = mode
        self.phase = phase
        switch (mode, phase) {
        case (_, .locked), (_, .lockedPressing):
            name = KitWords.send
            systemImage = "paperplane.fill"
            self.tone = tone
        case (_, .recording):
            name = Self.recordName
            systemImage = "waveform"
            self.tone = .danger
        case (.send, _):
            name = KitWords.send
            systemImage = "paperplane.fill"
            self.tone = tone
        case (.record, _):
            name = Self.recordName
            systemImage = "mic.fill"
            self.tone = tone
        case (.save, _):
            name = Self.saveName
            systemImage = "checkmark"
            self.tone = tone
        }
    }

    /// What activating the button does, with VoiceOver, Voice Control or a keyboard, in `mode` at `phase`: send or
    /// save; start a locked recording; send a locked one.
    static func activation(mode: SendButton.Mode, phase: SendButtonGesture.Phase) -> [SendButtonGesture.Output] {
        switch (mode, phase) {
        case (_, .locked), (_, .lockedPressing), (_, .recording):
            [.recordFinished]
        case (.record, _):
            [.recordStarted, .recordLocked]
        case (.send, _):
            [.send]
        case (.save, _):
            [.save]
        }
    }

    /// What VoiceOver adds to the icon button, which it reads by ``name``: while a recording goes on, "Send" and
    /// "Cancel" among its actions; on Send, "Send later" where the app schedules (`canSchedule`).
    func accessibility(canSchedule: Bool) -> ViewAccessibility {
        var actions: [ViewAccessibility.NamedAction] = []
        if phase.isRecording {
            actions = [
                ViewAccessibility.NamedAction(.kit(KitWords.send), runs: SendButtonGesture.Output.recordFinished),
                ViewAccessibility.NamedAction(
                    .kit(Self.cancelName),
                    runs: SendButtonGesture.Output.recordCancelled(.dismissed)
                )
            ]
        } else if mode == .send, canSchedule {
            actions = [ViewAccessibility.NamedAction(.kit(Self.sendLater), runs: SendButtonGesture.Output.schedule)]
        }
        return ViewAccessibility(actions: actions)
    }

    /// The words to announce for `output`: "Recording" as one starts, "Recording cancelled" as one is thrown away.
    static func announcement(for output: SendButtonGesture.Output) -> LocalizedStringResource? {
        switch output {
        case .recordStarted: recording
        case .recordCancelled: recordingCancelled
        default: nil
        }
    }

    /// "Record voice message".
    static var recordName: LocalizedStringResource {
        LocalizedStringResource(
            "Record voice message",
            bundle: #bundle,
            comment: "The name of the microphone button beside an empty message, which records a voice message."
        )
    }

    /// "Save".
    static var saveName: LocalizedStringResource {
        LocalizedStringResource(
            "Save",
            bundle: #bundle,
            comment: "The name of the button that saves a message being edited."
        )
    }

    /// "Send later".
    static var sendLater: LocalizedStringResource {
        LocalizedStringResource(
            "Send later",
            bundle: #bundle,
            comment: "VoiceOver's action on the Send button that asks when to send the message."
        )
    }

    /// "Cancel".
    static var cancelName: LocalizedStringResource {
        LocalizedStringResource(
            "Cancel",
            bundle: #bundle,
            comment: "VoiceOver's action on the Send button that throws away the voice message being recorded."
        )
    }

    /// "Recording".
    static var recording: LocalizedStringResource {
        LocalizedStringResource(
            "Recording",
            bundle: #bundle,
            comment: "What VoiceOver announces when a voice message starts recording."
        )
    }

    /// "Recording cancelled".
    static var recordingCancelled: LocalizedStringResource {
        LocalizedStringResource(
            "Recording cancelled",
            bundle: #bundle,
            comment: "What VoiceOver announces when a voice message being recorded is thrown away."
        )
    }
}

extension SendButtonGesture.Phase {
    /// Whether a recording goes on, held or locked.
    var isRecording: Bool {
        switch self {
        case .recording, .locked, .lockedPressing: true
        case .idle, .pressing, .cancelled: false
        }
    }
}

/// What a send button writes to the log, under "ui.send-button": what people send, save or schedule, and what happens
/// to their recordings. Never what's being sent.
struct SendButtonEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.send-button"

    /// Events written to `log`, under the send button's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person sent the draft.
    func sendTapped() {
        log.info("sendTapped")
    }

    /// A person saved the item being edited.
    func saveTapped() {
        log.info("saveTapped")
    }

    /// A person asked to send the draft later.
    func scheduleRequested() {
        log.info("scheduleRequested")
    }

    /// A recording started, asked for by `source`.
    func recordStarted(source: ActionSource) {
        log.info("recordStarted source=\(name: source)")
    }

    /// A person locked the recording.
    func recordLocked() {
        log.info("recordLocked")
    }

    /// A person sent the recording.
    func recordSent() {
        log.info("recordSent")
    }

    /// A recording was thrown away, for `reason`.
    func recordCancelled(reason: SendButton.CancelReason) {
        log.info("recordCancelled reason=\(name: reason)")
    }

    /// A recording was too short to keep.
    func tooShort() {
        log.warning("tooShort")
    }

    /// The system took the touch that held a recording, as an alert or a call does, so the recording was thrown away.
    func touchCancelled() {
        log.warning("touchCancelled")
    }

    /// A press on Send or Save ended without doing anything: the finger slid off, or the system took the touch.
    func pressAbandoned() {
        log.debug("pressAbandoned")
    }
}
