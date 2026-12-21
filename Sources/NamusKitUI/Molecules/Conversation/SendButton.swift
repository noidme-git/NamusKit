import NamusKitCore
import SwiftUI

/// A composer's main button: a microphone until there's something to send, then Send; Save while an item is being
/// edited. Hold Send to send later; hold the microphone to record, slide towards the leading edge to cancel, or slide
/// up to lock the recording and let go.
///
/// The app records and sends; the button tells it what people ask for.
///
/// ```swift
/// SendButton(mode: draft.isEmpty ? .record : .send) {
///     send(draft)
/// } onSchedule: {
///     askWhenToSend(draft)
/// } onRecord: { event in
///     switch event {
///     case .started: recorder.start()
///     case .locked: break
///     case .finished: recorder.stopAndSend()
///     case .cancelled: recorder.discard()
///     }
/// }
/// ```
///
/// - States: its ``Mode``, send, record or save; while recording, held, locked or slid away; disabled, as
///   `.disabled(true)` makes it. Held, it shows a waveform in danger's colours, a symbol as well as a colour; locked,
///   Send, which sends the recording.
/// - Interactions: a tap sends or saves; a press that slides off the button and lifts away from it does nothing, as a
///   system button does. Held for half a second and let go, Send asks to send later, where the app gives
///   `onSchedule`. In record mode a press starts a recording at once: let go to send it, slide twice the minimum tap
///   size towards the leading edge to cancel it, or slide up to lock it and let go, then tap to send it. A recording
///   under half a second is too short: it's cancelled, with the theme's warning haptic. Where the system takes the
///   touch, as an alert, a call or Control Centre does, a held recording is cancelled and announced, so nothing
///   records without a finger or a lock holding it. ``SendButtonTokens`` change both half seconds. Where the app
///   ends a recording without the button, as a recording bar's Delete does, it says so through `isRecording`: a
///   recording the button holds ends with it, so the next tap sends the draft rather than a recording that's gone.
///
/// VoiceOver and Voice Control call it "Send", "Record voice message" or "Save"; it never names the gesture. With
/// VoiceOver, activating the microphone starts a locked recording, announced as "Recording", with "Send" and "Cancel"
/// among its actions; "Send later" is among Send's actions where the app schedules. A hardware keyboard reaches it with
/// the theme's focus ring, as it does any button. It takes taps over at least ``HitArea/minimumSize``.
///
/// It writes to the log under "ui.send-button", at info: send, save and send later; a recording started, with how
/// (`gesture` or `accessibilityAction`), locked, sent, or cancelled, with why (`slid`, `dismissed`, `tooShort` or
/// `system`); at warning, a recording too short to keep, and one whose touch the system took; at debug, a press that
/// ended without doing anything. Never what's being sent.
///
/// Don't put it outside a composer: it's the one main action beside a draft.
///
/// - Made of: an ``IconButton`` in the primary style, its ``Icon`` the mode's symbol, a press and slide gesture, and
///   the theme's haptics and motion.
/// - Used by: ``MediaSendTemplate``'s caption, and an app's composers.
public struct SendButton: View {
    /// What the button does.
    public enum Mode: Sendable, Hashable, CaseIterable {
        /// Sends the draft: a paper plane.
        case send
        /// Records a voice message while held: a microphone.
        case record
        /// Saves an item being edited: a checkmark.
        case save
    }

    /// What happens to a recording, for the app's recorder.
    public enum RecordingEvent: Sendable, Hashable {
        /// A recording started: start recording.
        case started
        /// It was locked: it goes on without the finger.
        case locked
        /// Send it.
        case finished
        /// Throw it away, for `reason`.
        case cancelled(CancelReason)
    }

    /// Why a recording was thrown away.
    public enum CancelReason: Sendable, Hashable, CaseIterable {
        /// The person slid towards the leading edge.
        case slid
        /// The person dismissed it with the Cancel action, with VoiceOver or a keyboard.
        case dismissed
        /// It was too short to keep.
        case tooShort
        /// The system took the touch that held it, as an alert, a call or Control Centre does.
        case system
    }

    private let mode: Mode
    private let isRecording: Bool?
    private let onSend: () -> Void
    private let onSchedule: (() -> Void)?
    private let onRecord: (RecordingEvent) -> Void

    /// Creates a send button.
    ///
    /// - Parameters:
    ///   - mode: What it does now.
    ///   - isRecording: Whether the app's recorder is recording, where something besides the button can end a
    ///     recording, as a recording bar's Delete or Send does; nil, the default, where only the button ends one. As
    ///     it turns false, a recording the button holds, held or locked, ends with it.
    ///   - onSend: What a tap does in send and save mode: send the draft, or save the item being edited.
    ///   - onSchedule: What holding Send does, such as asking when to send; nil, the default, for no sending later.
    ///   - onRecord: What happens to a recording in record mode; nothing by default.
    public init(
        mode: Mode,
        isRecording: Bool? = nil,
        onSend: @escaping () -> Void,
        onSchedule: (() -> Void)? = nil,
        onRecord: @escaping (RecordingEvent) -> Void = { _ in }
    ) {
        self.init(
            mode: mode,
            isRecording: isRecording,
            onSend: onSend,
            onSchedule: onSchedule,
            onRecord: onRecord,
            gesture: SendButtonGesture()
        )
    }

    /// The button, as the public initialiser makes it, its press and slide already at `gesture`, such as a locked
    /// recording.
    init(
        mode: Mode,
        isRecording: Bool? = nil,
        onSend: @escaping () -> Void,
        onSchedule: (() -> Void)?,
        onRecord: @escaping (RecordingEvent) -> Void,
        gesture: SendButtonGesture
    ) {
        self.mode = mode
        self.isRecording = isRecording
        self.onSend = onSend
        self.onSchedule = onSchedule
        self.onRecord = onRecord
        _gesture = State(initialValue: gesture)
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @State private var gesture: SendButtonGesture
    @State private var size = CGSize.zero
    /// Whether a touch is down: it turns false whenever a touch ends, also where the system took it and `onEnded`
    /// never runs.
    @GestureState private var touchIsDown = false

    /// The button.
    public var body: some View {
        let tokens = theme.components.sendButton
        let look = SendButtonLook(mode: mode, phase: gesture.phase, tone: tokens.resolvedTone)
        IconButton(title: Text(look.name), systemImage: look.systemImage, style: .primary(look.tone), role: nil) {
            run(SendButtonLook.activation(mode: mode, phase: gesture.phase), source: .accessibilityAction)
        }
        .controlSize(tokens.resolvedControlSize)
        .pressResponse(isPressed: gesture.isPressed)
        .onGeometryChange(for: CGSize.self, of: \.size) { size = $0 }
        .highPriorityGesture(touches(tokens: tokens))
        .viewAccessibility(look.accessibility(canSchedule: onSchedule != nil)) { (output: SendButtonGesture.Output) in
            run([output], source: .accessibilityAction)
        }
        .haptic(.impact, trigger: gesture.recordingCount)
        .haptic(.warning, trigger: gesture.cancelCount)
        .motion(.quick, value: look.systemImage)
        .onChange(of: touchIsDown) { _, isDown in
            // A touch the system took ends without `onEnded`: it ends here, so nothing records without a finger and
            // the next touch starts afresh.
            guard !isDown else { return }
            run(gesture.touchCancelled(), source: .gesture)
        }
        .onChange(of: isRecording) { _, isRecording in
            // The app's recorder stopped without the button: the recording ends here too, with nothing to send.
            if isRecording == false {
                gesture.recordingEnded()
            }
        }
    }

    /// The press and slide: what each touch asks for, from the gesture's rules, with the hold times in `tokens`.
    private func touches(tokens: SendButtonTokens) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($touchIsDown) { _, isDown, _ in isDown = true }
            .onChanged { value in
                let outputs: [SendButtonGesture.Output] = if gesture.isTouching {
                    gesture.moved(by: value.translation, layoutDirection: layoutDirection)
                } else {
                    gesture.pressed(at: value.time, mode: mode)
                }
                run(outputs, source: .gesture)
            }
            .onEnded { value in
                let outputs = gesture.released(
                    at: value.time,
                    isInside: SendButtonGesture.isInside(value.location, size: size),
                    mode: mode,
                    canSchedule: onSchedule != nil,
                    tokens: tokens
                )
                run(outputs, source: .gesture)
            }
    }

    /// Does what `outputs` ask, in order: writes each, runs the app's closure for it, and announces a recording that
    /// starts or is cancelled.
    private func run(_ outputs: [SendButtonGesture.Output], source: ActionSource) {
        if source == .accessibilityAction {
            gesture.apply(outputs)
        }
        for output in outputs {
            Self.perform(output, source: source, events: SendButtonEvents(log: log)) { output in
                switch output {
                case .send, .save: onSend()
                case .schedule: onSchedule?()
                default: output.recordingEvent.map(onRecord)
                }
            }
            guard var words = SendButtonLook.announcement(for: output) else { continue }
            words.locale = locale
            announcer.announce(String(localized: words))
        }
    }

    /// What `output` does: writes it to `events`, then hands it to `run`, which runs the app's closure for it.
    static func perform(
        _ output: SendButtonGesture.Output,
        source: ActionSource,
        events: SendButtonEvents,
        run: (SendButtonGesture.Output) -> Void
    ) {
        switch output {
        case .send: events.sendTapped()
        case .save: events.saveTapped()
        case .schedule: events.scheduleRequested()
        case .pressAbandoned: events.pressAbandoned()
        case .recordStarted: events.recordStarted(source: source)
        case .recordLocked: events.recordLocked()
        case .recordFinished: events.recordSent()
        case .recordCancelled(let reason): events.recordCancelled(reason: reason)
        }
        run(output)
    }
}

#Preview("Send button") {
    ThemesPreview {
        SendButton(mode: .send) {}
        SendButton(mode: .record) {}
        SendButton(mode: .save) {}
        SendButton(mode: .send) {}
            .disabled(true)
    }
}
