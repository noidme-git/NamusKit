import Testing
@testable import NamusKitRTC

struct CallAudioPolicyTests {
    let policy = CallAudio.Policy()
    let receiver = AudioRoute(outputs: [.receiver])
    let headset = AudioRoute(outputs: [.bluetoothHandsFree])

    @Test("A video call at the receiver goes to the speaker; on a headset, or with the speaker on, it stays")
    func videoTakesTheSpeaker() {
        #expect(policy.turnsSpeakerOn(asVideoStartsOn: receiver, isSpeakerOn: false))
        #expect(!policy.turnsSpeakerOn(asVideoStartsOn: headset, isSpeakerOn: false))
        #expect(!policy.turnsSpeakerOn(asVideoStartsOn: receiver, isSpeakerOn: true))
        let voiceOnly = CallAudio.Policy(videoUsesSpeaker: false)
        #expect(!voiceOnly.turnsSpeakerOn(asVideoStartsOn: receiver, isSpeakerOn: false))
    }

    @Test("A video call whose device went away goes to the speaker; a voice call, or another reason, doesn't")
    func lostDeviceDuringVideo() {
        #expect(policy.turnsSpeakerOn(afterRouteChange: .oldDeviceUnavailable, to: receiver, isVideo: true))
        #expect(!policy.turnsSpeakerOn(afterRouteChange: .oldDeviceUnavailable, to: receiver, isVideo: false))
        #expect(!policy.turnsSpeakerOn(afterRouteChange: .newDeviceAvailable, to: receiver, isVideo: true))
        #expect(!policy.turnsSpeakerOn(afterRouteChange: .oldDeviceUnavailable, to: headset, isVideo: true))
    }

    @Test("After an interruption the session comes back when the system says so, or always if asked")
    func interruptions() {
        #expect(policy.reactivates(afterInterruptionEndedWith: true))
        #expect(!policy.reactivates(afterInterruptionEndedWith: false))
        #expect(CallAudio.Policy(resumesAfterEveryInterruption: true).reactivates(afterInterruptionEndedWith: false))
    }
}
