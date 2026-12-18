import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A call's screen: each state's phase, controls and status; answering, declining, ending, calling again and closing;
/// the toggles; a group of four; a weak link; the call made small; a call from a conversation; what it writes, and its
/// drawing in both directions and at the largest text size.
@MainActor
struct CallPageTests {
    private let now = SampleChats.moment

    @Test("Each state is the call in its phase", arguments: [
        (CallState.incoming, CallPhase.incoming),
        (.ringing, .outgoing),
        (.connectedVoice, .connected),
        (.video, .connected),
        (.group, .connected),
        (.reconnecting, .reconnecting),
        (.videoPaused, .connected),
        (.minimized, .connected),
        (.ended, .ended)
    ])
    func phases(state: CallState, phase: CallPhase) {
        #expect(OngoingCall(state, now: now).phase == phase)
    }

    @Test("Ringing here offers Decline and Accept; under way, the toggles and End; over, Close and Call Again")
    func controls() {
        #expect(OngoingCall(.incoming, now: now).controls.map(\.control) == [.decline, .answer])
        #expect(OngoingCall(.ringing, now: now).controls.map(\.control) == [.speaker, .camera, .mute, .end])
        #expect(OngoingCall(.connectedVoice, now: now).controls.map(\.control) == [.speaker, .camera, .mute, .end])
        #expect(OngoingCall(.video, now: now).controls.map(\.control) == [.flipCamera, .camera, .mute, .end])
        #expect(OngoingCall(.ended, now: now).controls.map(\.control) == [.close, .callAgain])
    }

    @Test("The header says how the call goes, and once it connects its time runs, stopping when it ends")
    func status() {
        #expect(OngoingCall(.incoming, now: now).status == "Incoming voice call")
        #expect(OngoingCall(.ringing, now: now).status == "Ringing…")
        #expect(OngoingCall(.reconnecting, now: now).status == "Reconnecting…")
        let connected = OngoingCall(.connectedVoice, now: now)
        #expect(connected.status == nil)
        #expect(connected.connectedSince == now.addingTimeInterval(-272))
        let ended = OngoingCall(.ended, now: now)
        #expect(ended.status == "Call ended")
        #expect(ended.endedAt == now)
    }

    @Test("Accept connects; Decline and End end the call, its time stopped; Call Again rings again; Close closes")
    func pressing() {
        var incoming = OngoingCall(.incoming, now: now)
        incoming.press(.answer, at: now)
        #expect(incoming.phase == .connected)
        #expect(incoming.connectedSince == now)
        var declined = OngoingCall(.incoming, now: now)
        declined.press(.decline, at: now)
        #expect(declined.phase == .ended)

        var call = OngoingCall(.connectedVoice, now: now)
        let later = now.addingTimeInterval(30)
        call.press(.end, at: later)
        #expect(call.phase == .ended)
        #expect(call.endedAt == later)
        call.press(.callAgain, at: later)
        #expect(call.phase == .outgoing)
        #expect(call.connectedSince == nil)
        #expect(call.endedAt == nil)

        var over = OngoingCall(.ended, now: now)
        over.press(.close, at: now)
        #expect(over.isClosed)
    }

    @Test("Mute, speaker and camera turn over and say so; the camera turns a voice call to video")
    func toggles() {
        var call = OngoingCall(.connectedVoice, now: now)
        call.press(.mute, at: now)
        call.press(.speaker, at: now)
        #expect(call.controls.first { $0.control == .mute }?.isOn == true)
        #expect(call.controls.first { $0.control == .speaker }?.isOn == true)
        #expect(call.you.isMuted)
        #expect(!call.hasVideo)
        call.press(.camera, at: now)
        #expect(call.hasVideo)
        #expect(call.you.video == .on)
        #expect(call.controls.map(\.control) == [.flipCamera, .camera, .mute, .end])
    }

    @Test("A group call shows three people, then you: who's muted, who's speaking, whose video is on")
    func group() {
        let call = OngoingCall(.group, now: now)
        #expect(call.title == "Weekend trek")
        #expect(call.others.map(\.name) == ["Farhan", "Priya", "Devika"])
        #expect(call.you.name == "You")
        #expect(call.others.map(\.isMuted) == [true, false, false])
        #expect(call.others.map(\.isSpeaking) == [false, true, false])
        #expect(call.others.map(\.video) == [.off, .off, .on])
    }

    @Test("A weak link pauses the other person's video and says the connection is poor")
    func weakLink() {
        let paused = OngoingCall(.videoPaused, now: now)
        #expect(paused.others.map(\.video) == [.paused])
        #expect(paused.notice == "Poor connection")
        #expect(OngoingCall(.reconnecting, now: now).notice == "Poor connection")
        #expect(OngoingCall(.video, now: now).notice == nil)
    }

    @Test("Made small, the call shows as a bar; ending it from the bar shows the call ended")
    func minimized() {
        var call = OngoingCall(.minimized, now: now)
        #expect(call.isMinimized)
        call.press(.end, at: now)
        #expect(!call.isMinimized)
        #expect(call.phase == .ended)
    }

    @Test("Made small, the call sits over its own conversation, or a new one with someone the person hasn't written to")
    func conversationUnderTheBar() {
        #expect(OngoingCall(.minimized, now: now).conversation(at: now).id == SampleChats.featured.id)
        let farhan = OngoingCall(.ringing, now: now).conversation(at: now)
        #expect(farhan.subject == .person(SampleChats.contact("c102")))
        #expect(farhan.messages.isEmpty)
    }

    @Test("A call from a conversation rings the person, or everyone in the group, with video where asked")
    func calling() {
        let voice = OngoingCall(calling: .person(SampleChats.contact("c102")), hasVideo: false)
        #expect(voice.phase == .outgoing)
        #expect(voice.title == "Farhan")
        #expect(!voice.hasVideo)
        #expect(OngoingCall(calling: .person(SampleChats.featured), hasVideo: true).hasVideo)
        let group = OngoingCall(calling: .group(SampleChats.group("g201")), hasVideo: false)
        #expect(group.others.count == 4)
    }

    @Test("Each state writes its phase, and nothing written carries who's on the call", arguments: [
        (CallState.incoming, "callPhase phase=incoming"),
        (.ringing, "callPhase phase=outgoing"),
        (.connectedVoice, "callPhase phase=connected"),
        (.group, "callPhase phase=connected"),
        (.reconnecting, "callPhase phase=reconnecting"),
        (.minimized, "callPhase phase=connected"),
        (.ended, "callPhase phase=ended")
    ])
    func states(state: CallState, phase: String) {
        let entries = PageChecks.entries(of: NavigationStack { CallPage(state: state, now: now) })
        let written = PageChecks.written(entries, in: CallTemplateEvents.category)
        #expect(written.contains(LogCoverageTests.Written(.notice, phase)))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.chatWords)
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left", arguments: CallState.allCases)
    func draws(state: CallState) throws {
        try PageChecks.expectDraws(CallPage(state: state, now: now))
    }

    @Test("At the largest text size the group call still draws inside a phone's screen, in both directions")
    func largestText() throws {
        try PageChecks.expectDraws(CallPage(state: .group, now: now).environment(\.dynamicTypeSize, .accessibility5))
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: CallPage(state: .connectedVoice, now: now).frame(width: PageChecks.width, height: PageChecks.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
