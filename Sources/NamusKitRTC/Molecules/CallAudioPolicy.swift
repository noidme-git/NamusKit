extension CallAudio {
    /// Where a call's sound goes when the call or its route changes, and when its audio comes back.
    ///
    /// A video call is held away from the face, so its sound belongs on the speaker unless a headset, a car or the
    /// person chose otherwise: as a call becomes a video call at the receiver, and as the device that had a video
    /// call's sound goes away, the sound goes to the speaker.
    public struct Policy: Sendable, Hashable {
        /// Whether a video call's sound goes to the speaker when it would otherwise play at the receiver.
        public var videoUsesSpeaker: Bool
        /// Whether the session comes back after an interruption the system doesn't say to resume from. Off by
        /// default: the system's word is followed.
        public var resumesAfterEveryInterruption: Bool

        /// Creates a policy.
        public init(videoUsesSpeaker: Bool = true, resumesAfterEveryInterruption: Bool = false) {
            self.videoUsesSpeaker = videoUsesSpeaker
            self.resumesAfterEveryInterruption = resumesAfterEveryInterruption
        }

        /// Whether the speaker comes on as a call becomes a video call with its sound on `route`.
        public func turnsSpeakerOn(asVideoStartsOn route: AudioRoute, isSpeakerOn: Bool) -> Bool {
            videoUsesSpeaker && !isSpeakerOn && route.isAtReceiver
        }

        /// Whether the speaker comes on after the route changed for `reason` to `route`: the device a video call's sound
        /// was on went away, and the system put it at the receiver.
        public func turnsSpeakerOn(
            afterRouteChange reason: AudioSessionEvent.RouteChangeReason,
            to route: AudioRoute,
            isVideo: Bool
        ) -> Bool {
            videoUsesSpeaker && isVideo && reason == .oldDeviceUnavailable && route.isAtReceiver
        }

        /// Whether the session is turned on again after an interruption ended.
        public func reactivates(afterInterruptionEndedWith shouldResume: Bool) -> Bool {
            shouldResume || resumesAfterEveryInterruption
        }
    }
}
