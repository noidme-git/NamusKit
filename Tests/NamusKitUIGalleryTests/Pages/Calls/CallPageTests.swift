import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// A call's screen: each state's phase, controls and status; answering, declining, ending, calling again and closing;
/// the toggles; a group of four; a weak link; when it can be made small, and leaving its screen; the call made small
/// over its conversation; a call from a conversation; what it writes, and its drawing in both directions and at the
/// largest text size.
@MainActor
struct CallPageTests {
    private let now = SampleChats.moment
    /// When a drawing opens the page: now, as the gallery opens it. The kit's timers count on the real clock, so a call
    /// set up at the samples' moment drew how long since that moment it had run, hundreds of hours by now, and at the
    /// largest text size its status took more lines than a call's does.
    private let drawnNow = Date.now

    @Test("Each state is the call in its phase", arguments: [
        (CallPageState.incoming, CallPhase.incoming),
        (.ringing, .outgoing),
        (.connectedVoice, .connected),
        (.video, .connected),
        (.group, .connected),
        (.reconnecting, .reconnecting),
        (.videoPaused, .connected),
        (.minimized, .connected),
        (.ended, .ended)
    ])
    func phases(state: CallPageState, phase: CallPhase) {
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

    @Test("Made small, the call shows as a bar; ending it from the bar shows the call ended, full size")
    func minimized() {
        var call = OngoingCall(.minimized, now: now)
        #expect(call.isMinimized)
        call.press(.end, at: now)
        #expect(!call.isMinimized)
        #expect(call.phase == .ended)
    }

    @Test("A call can be made small while it goes on and is full size; not while it rings here, nor once it's over")
    func minimizing() {
        #expect(!OngoingCall(.incoming, now: now).canMinimize)
        #expect(!OngoingCall(.ended, now: now).canMinimize)
        #expect(!OngoingCall(.minimized, now: now).canMinimize, "it's small already")
        #expect(OngoingCall(.ringing, now: now).canMinimize)
        #expect(OngoingCall(.connectedVoice, now: now).canMinimize)
        #expect(OngoingCall(.reconnecting, now: now).canMinimize)
    }

    @Test("Leaving the screen another way than its controls makes a live call small, and closes one that's over")
    func leaving() {
        var live = OngoingCall(.connectedVoice, now: now)
        #expect(live.showsScreen)
        live.leave()
        #expect(live.isMinimized)
        #expect(live.isLive, "leaving never ends the call")
        #expect(!live.showsScreen)
        var over = OngoingCall(.ended, now: now)
        over.leave()
        #expect(over.isClosed)
        #expect(!over.showsScreen)
    }

    @Test("The minimized state is the conversation the call was started from, holding the call made small")
    func minimizedState() {
        let entries = PageChecks.entries(of: NavigationStack { CallPage(state: .minimized, now: now) })
        #expect(PageChecks.written(entries, in: OngoingBarEvents.category).first
            == Written(.notice, "appeared time=running stop=true"))
        #expect(PageChecks.written(entries, in: ConversationTemplateEvents.category)
            .contains(Written(.notice, "appeared phase=loaded")))
        #expect(PageChecks.written(entries, in: CallTemplateEvents.category).isEmpty, "no call screen under the bar")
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

    @Test(
        "Each state writes its phase, or its bar made small, and nothing written carries who's on the call",
        arguments: CallPageState.allCases
    )
    func states(state: CallPageState) {
        let entries = PageChecks.entries(of: NavigationStack { CallPage(state: state, now: now) })
        let (category, line) = Self.written(by: state)
        #expect(PageChecks.written(entries, in: category).contains(Written(.notice, line)))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.chatWords)
    }

    /// What each state writes as it shows: the call's phase, or, made small, its bar over the conversation.
    private static func written(by state: CallPageState) -> (category: String, line: String) {
        switch state {
        case .incoming: (CallTemplateEvents.category, "callPhase phase=incoming")
        case .ringing: (CallTemplateEvents.category, "callPhase phase=outgoing")
        case .connectedVoice, .video, .group, .videoPaused: (CallTemplateEvents.category, "callPhase phase=connected")
        case .reconnecting: (CallTemplateEvents.category, "callPhase phase=reconnecting")
        case .ended: (CallTemplateEvents.category, "callPhase phase=ended")
        case .minimized: (OngoingBarEvents.category, "appeared time=running stop=true")
        }
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: CallPageState.allCases
    )
    func draws(state: CallPageState) throws {
        try PhoneScreen.expectDraws(CallPage(state: state, now: drawnNow))
    }

    @Test("At the largest text size the group call still draws inside a phone's screen, in both directions")
    func largestText() throws {
        try PhoneScreen.expectDraws(
            CallPage(state: .group, now: drawnNow).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: CallPage(state: .connectedVoice, now: now).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
