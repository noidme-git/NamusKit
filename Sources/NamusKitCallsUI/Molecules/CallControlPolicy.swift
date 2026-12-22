import NamusKitCalls

/// Which controls a call screen shows for a call, in which order, and when each can be used.
///
/// - **Ringing here:** decline, then answer.
/// - **Any other live call:** the speaker, the camera, flipping the camera, mute, adding someone, then end. The camera
///   and its flip show only where the policy allows video, the flip only once the call has video or the camera is on,
///   and adding someone only where calls may hold more than two. A voice call's camera waits until the call is through,
///   as turning it on asks the other side to switch to video; the flip waits for the camera, and adding someone for the
///   call to be through with room for one more. A call on hold can be muted, moved to the speaker, have its camera
///   turned off, and be ended.
/// - **Ended:** close, then call again, when the end screen stays for the person to read why; nothing when it closes
///   by itself.
///
/// The defaults are voice calls of two. Video and calls of more are opt-in, here and in the app's NamusKitCalls
/// `CallMediaService`, which implements the camera and adding people for them:
///
/// ```swift
/// // Video, and group calls of five: the person and up to four others.
/// let policy = CallControlPolicy(allowsVideo: true, maximumOtherParticipants: 4)
/// ```
public struct CallControlPolicy: Sendable, Hashable {
    /// Whether calls may have video: the camera controls show, and a voice call can turn its camera on. The app's
    /// `CallMediaService` implements the camera for it.
    public var allowsVideo: Bool
    /// The most people a call may hold besides the person on this device, those asked to join included. One, for
    /// calls of two, never offers adding someone.
    public var maximumOtherParticipants: Int

    /// Creates a policy.
    ///
    /// - Parameters:
    ///   - allowsVideo: Whether calls may have video; false by default, as the `CallMediaService`'s camera methods
    ///     refuse until the app implements them.
    ///   - maximumOtherParticipants: The most people a call may hold besides the person; one by default, for calls of
    ///     two. At least one.
    public init(allowsVideo: Bool = false, maximumOtherParticipants: Int = 1) {
        precondition(maximumOtherParticipants >= 1, "A call holds at least one other person.")
        self.allowsVideo = allowsVideo
        self.maximumOtherParticipants = maximumOtherParticipants
    }

    /// What the policy decides by: the call shown and what this device's media is doing.
    struct Context: Sendable, Hashable {
        /// Where the call stands.
        var state: CallState
        /// Whether it's a video call.
        var hasVideo = false
        /// Whether the microphone is muted.
        var isMuted = false
        /// Where the sound goes.
        var audioOutput: AudioOutput = .receiver
        /// Whether the camera is on.
        var isCameraOn = false
        /// How many people the call holds besides the person, those asked to join included.
        var participantCount = 1
        /// How the call ended, for one that has.
        var ending: CallEnding?
    }

    /// The controls for a call in `context`, in the order the screen shows them.
    func controls(for context: Context) -> [CallControlItem] {
        switch context.state {
        case .idle:
            return []
        case .incomingRinging:
            return [CallControlItem(.decline), CallControlItem(.answer)]
        case .ended:
            guard let ending = context.ending, !ending.closesByItself else { return [] }
            return [CallControlItem(.close), CallControlItem(.callAgain)]
        case .outgoingRinging, .connecting, .connected, .reconnecting, .held:
            return liveControls(context).map { control in
                CallControlItem(
                    control,
                    isOn: isOn(control, in: context),
                    isEnabled: isEnabled(control, in: context)
                )
            }
        }
    }

    /// Whether the screen offers `control`, ready to use, for a call in `context`.
    func allows(_ control: CallControl, in context: Context) -> Bool {
        controls(for: context).contains { $0.control == control && $0.isEnabled }
    }

    /// The controls a live call that doesn't ring here shows, in order.
    private func liveControls(_ context: Context) -> [CallControl] {
        var controls: [CallControl] = [.speaker]
        if allowsVideo {
            controls.append(.camera)
            if context.hasVideo || context.isCameraOn {
                controls.append(.flipCamera)
            }
        }
        controls.append(.mute)
        if maximumOtherParticipants > 1 {
            controls.append(.addParticipant)
        }
        controls.append(.end)
        return controls
    }

    private func isOn(_ control: CallControl, in context: Context) -> Bool {
        switch control {
        case .mute: context.isMuted
        case .speaker: context.audioOutput == .speaker
        case .camera: context.isCameraOn
        default: false
        }
    }

    private func isEnabled(_ control: CallControl, in context: Context) -> Bool {
        let isHeld = context.state == .held
        switch control {
        case .camera:
            // A camera that's on can always go off; one that's off waits until it can send video.
            return context.isCameraOn || (!isHeld && (context.hasVideo || context.state == .connected))
        case .flipCamera:
            return !isHeld && context.isCameraOn
        case .addParticipant:
            return context.state == .connected && context.participantCount < maximumOtherParticipants
        case .speaker, .mute, .end:
            return true
        case .answer, .decline, .callAgain, .close:
            return false
        }
    }
}
