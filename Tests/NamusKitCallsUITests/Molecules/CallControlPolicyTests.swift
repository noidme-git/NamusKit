import NamusKitCalls
import Testing
@testable import NamusKitCallsUI

@Suite("Which controls a call screen shows")
struct CallControlPolicyTests {
    typealias Context = CallControlPolicy.Context

    let policy = CallControlPolicy(allowsVideo: true)
    let groupPolicy = CallControlPolicy(allowsVideo: true, maximumOtherParticipants: 3)
    let voiceOnly = CallControlPolicy()

    func controls(_ policy: CallControlPolicy, _ context: Context) -> [CallControl] {
        policy.controls(for: context).map(\.control)
    }

    func item(_ control: CallControl, _ policy: CallControlPolicy, _ context: Context) -> CallControlItem? {
        policy.controls(for: context).first { $0.control == control }
    }

    // MARK: Which show

    @Test("By default, calls are voice calls of two, as the media service's defaults are")
    func defaults() {
        let defaults = CallControlPolicy()
        #expect(defaults.allowsVideo == false)
        #expect(defaults.maximumOtherParticipants == 1)
        #expect(controls(defaults, Context(state: .connected, hasVideo: true)) == [.speaker, .mute, .end])
    }

    @Test("A call ringing here offers decline, then answer")
    func ringingHere() {
        let items = policy.controls(for: Context(state: .incomingRinging, hasVideo: true))
        #expect(items == [CallControlItem(.decline), CallControlItem(.answer)])
    }

    @Test("A voice call offers the speaker, the camera, mute and end, in that order")
    func voiceCall() {
        for state in [CallState.outgoingRinging, .connecting, .connected, .reconnecting, .held] {
            #expect(controls(policy, Context(state: state)) == [.speaker, .camera, .mute, .end], "\(state)")
        }
    }

    @Test("A video call, or a call with the camera on, offers flipping the camera after the camera")
    func videoCall() {
        let video: [CallControl] = [.speaker, .camera, .flipCamera, .mute, .end]
        #expect(controls(policy, Context(state: .connected, hasVideo: true)) == video)
        #expect(controls(policy, Context(state: .connected, isCameraOn: true)) == video)
    }

    @Test("An app without video never offers the camera")
    func withoutVideo() {
        let context = Context(state: .connected, hasVideo: true, isCameraOn: true)
        #expect(controls(voiceOnly, context) == [.speaker, .mute, .end])
        #expect(voiceOnly.allows(.camera, in: context) == false)
    }

    @Test("Calls of more than two offer adding someone before end")
    func groupCalls() {
        #expect(controls(groupPolicy, Context(state: .connected)) == [.speaker, .camera, .mute, .addParticipant, .end])
        #expect(controls(policy, Context(state: .connected)).contains(.addParticipant) == false)
    }

    @Test("An end that stays offers close, then call again; one that goes by itself offers nothing")
    func ended() {
        let stays = CallEnding(reason: .unanswered, direction: .outgoing)
        #expect(controls(policy, Context(state: .ended(.unanswered), ending: stays)) == [.close, .callAgain])
        let goes = CallEnding(reason: .hungUp, direction: .outgoing, duration: .seconds(30))
        #expect(controls(policy, Context(state: .ended(.hungUp), ending: goes)).isEmpty)
        #expect(controls(policy, Context(state: .ended(.hungUp))).isEmpty)
    }

    @Test("A call that hasn't started offers nothing")
    func idle() {
        #expect(policy.controls(for: Context(state: .idle)).isEmpty)
    }

    // MARK: On and off

    @Test("Mute is on while muted, the speaker only while the sound is on it, the camera while it's on")
    func toggles() {
        let muted = Context(state: .connected, isMuted: true, audioOutput: .speaker, isCameraOn: true)
        #expect(item(.mute, policy, muted)?.isOn == true)
        #expect(item(.speaker, policy, muted)?.isOn == true)
        #expect(item(.camera, policy, muted)?.isOn == true)
        #expect(item(.end, policy, muted)?.isOn == false)
        for route in [AudioOutput.receiver, .headphones, .bluetooth, .car] {
            #expect(item(.speaker, policy, Context(state: .connected, audioOutput: route))?.isOn == false, "\(route)")
        }
        #expect(item(.mute, policy, Context(state: .connected))?.isOn == false)
    }

    @Test("An item that isn't a toggle is never on")
    func nonTogglesAreOff() {
        #expect(CallControlItem(.end, isOn: true).isOn == false)
        #expect(CallControlItem(.mute, isOn: true).isOn)
        #expect(CallControl.allCases.filter(\.isToggle) == [.mute, .speaker, .camera])
    }

    // MARK: When each can be used

    @Test("A voice call's camera waits until the call is through; a video call's is ready at once")
    func cameraWaits() {
        for state in [CallState.outgoingRinging, .connecting, .reconnecting] {
            #expect(item(.camera, policy, Context(state: state))?.isEnabled == false, "\(state)")
            #expect(item(.camera, policy, Context(state: state, hasVideo: true))?.isEnabled == true, "\(state)")
        }
        #expect(item(.camera, policy, Context(state: .connected))?.isEnabled == true)
    }

    @Test("Flipping waits for the camera")
    func flipWaits() {
        #expect(item(.flipCamera, policy, Context(state: .connected, hasVideo: true))?.isEnabled == false)
        let cameraOn = Context(state: .connected, hasVideo: true, isCameraOn: true)
        #expect(item(.flipCamera, policy, cameraOn)?.isEnabled == true)
    }

    @Test("Adding someone waits for the call to be through, with room for one more")
    func addingWaits() {
        #expect(item(.addParticipant, groupPolicy, Context(state: .connected, participantCount: 2))?.isEnabled == true)
        #expect(item(.addParticipant, groupPolicy, Context(state: .connected, participantCount: 3))?.isEnabled == false)
        for state in [CallState.outgoingRinging, .connecting, .reconnecting, .held] {
            #expect(item(.addParticipant, groupPolicy, Context(state: state))?.isEnabled == false, "\(state)")
        }
    }

    @Test("A call on hold can be muted, moved to the speaker, have its camera turned off, and ended")
    func held() {
        let held = Context(state: .held, hasVideo: true)
        #expect(item(.speaker, policy, held)?.isEnabled == true)
        #expect(item(.mute, policy, held)?.isEnabled == true)
        #expect(item(.end, policy, held)?.isEnabled == true)
        #expect(item(.camera, policy, held)?.isEnabled == false)
        #expect(item(.flipCamera, policy, held)?.isEnabled == false)
        let heldWithCamera = Context(state: .held, hasVideo: true, isCameraOn: true)
        #expect(item(.camera, policy, heldWithCamera)?.isEnabled == true)
        #expect(item(.flipCamera, policy, heldWithCamera)?.isEnabled == false)
    }

    @Test("The policy allows a control only when it shows, ready to use")
    func allows() {
        let connected = Context(state: .connected)
        #expect(policy.allows(.mute, in: connected))
        #expect(policy.allows(.flipCamera, in: connected) == false)
        #expect(policy.allows(.answer, in: connected) == false)
        #expect(policy.allows(.answer, in: Context(state: .incomingRinging)))
        #expect(policy.allows(.mute, in: Context(state: .incomingRinging)) == false)
    }
}
