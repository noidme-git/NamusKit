/// A button on a call screen.
///
/// A ``CallScreenModel`` lists the ones the shown call offers in ``CallScreenModel/controls``, in order, each as a
/// ``CallControlItem`` that says whether it's on and whether it can be used now. The ``CallControlPolicy`` decides
/// which show when.
public enum CallControl: Sendable, Hashable, CaseIterable {
    /// Answers the call ringing here.
    case answer
    /// Declines the call ringing here.
    case decline
    /// Hangs up, or cancels a call still ringing at the other end.
    case end
    /// Mutes and unmutes the microphone.
    case mute
    /// Puts the sound on the loudspeaker, and takes it off.
    case speaker
    /// Turns the camera on and off; in a voice call, turning it on makes it a video call.
    case camera
    /// Switches between the front and back cameras.
    case flipCamera
    /// Asks someone else to join the call.
    case addParticipant
    /// Calls the same person again, from the end screen of a call that didn't happen or dropped.
    case callAgain
    /// Closes the end screen.
    case close

    /// Whether the control turns something on and off: mute, speaker and camera.
    public var isToggle: Bool {
        switch self {
        case .mute, .speaker, .camera: true
        default: false
        }
    }

    /// The control's name, for logs.
    var logName: String {
        switch self {
        case .answer: "answer"
        case .decline: "decline"
        case .end: "end"
        case .mute: "mute"
        case .speaker: "speaker"
        case .camera: "camera"
        case .flipCamera: "flipCamera"
        case .addParticipant: "addParticipant"
        case .callAgain: "callAgain"
        case .close: "close"
        }
    }
}

/// One button on a call screen, as the screen shows it now: which control, whether it's on, and whether it can be used.
///
/// A control the call can't use yet shows dimmed rather than going, so the row doesn't move: a voice call's camera
/// before the call is through, flipping the camera while it's off, adding someone to a call that's full.
///
/// ```swift
/// ForEach(model.controls) { item in
///     ControlButton(item.control, isOn: item.isOn) { await perform(item.control) }
///         .disabled(!item.isEnabled)
/// }
/// ```
public struct CallControlItem: Sendable, Hashable, Identifiable {
    /// The control.
    public let control: CallControl
    /// Whether the control's on: muted, on the speaker, the camera on. Always false for a control that isn't a toggle.
    public var isOn: Bool
    /// Whether the control can be used now.
    public var isEnabled: Bool

    /// Creates a control's item, for previews and tests: a model makes its own.
    ///
    /// - Parameters:
    ///   - control: The control.
    ///   - isOn: Whether it's on; ignored, as false, for a control that isn't a toggle. False by default.
    ///   - isEnabled: Whether it can be used now. True by default.
    public init(_ control: CallControl, isOn: Bool = false, isEnabled: Bool = true) {
        self.control = control
        self.isOn = control.isToggle && isOn
        self.isEnabled = isEnabled
    }

    /// The control, which a screen shows once.
    public var id: CallControl {
        control
    }
}
