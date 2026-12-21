import SwiftUI

/// A call's screen: on a voice call with one person, who it's with and how it goes, its time running once connected;
/// on a call with video or in a group, everyone's tile, the person's own last, with how the call goes over them; a
/// note while the link is weak; and the controls, which answer or decline a call ringing here, turn the speaker, the
/// camera and the microphone, and end it. Made small, the call is a bar over its conversation that goes back to it
/// or ends it, and the conversation under it starts no second call. Once it's over, Close leaves and Call Again rings
/// again.
///
/// It fills the call template with a ``CallHeader``, a ``ParticipantGrid`` of ``ParticipantTile``s,
/// ``InlineNotice``s and ``CallControls``, and puts an ``OngoingBar`` over the ``ConversationPage`` while the call is
/// small.
struct CallPage: View {
    @State private var call: OngoingCall
    /// The person shown large on a call with video or in a group.
    @State private var focused: CallParticipant.ID?
    /// The corner the person's own tile rests in on a call with one person.
    @State private var yourCorner = ScreenCorner.bottomTrailing
    /// The moment the call's conversation is drawn at, under the call made small.
    private let now: Date

    @Environment(\.dismiss) private var dismiss

    /// The call in `state`, at `now`. The state sets the page up once, as it opens; the shell draws a state it switches
    /// to afresh, with `.id(state)`.
    init(state: CallState, now: Date = .now) {
        _call = State(initialValue: OngoingCall(state, now: now))
        self.now = now
    }

    /// A call the person makes to `subject`, from its conversation, its info or the calls list, with their camera on
    /// where `hasVideo`.
    init(calling subject: SampleChatSubject, hasVideo: Bool) {
        _call = State(initialValue: OngoingCall(calling: subject, hasVideo: hasVideo))
        now = .now
    }

    var body: some View {
        ZStack {
            if call.isMinimized {
                ConversationPage(chat: call.conversation(at: now), isInCall: true)
                    .safeAreaInset(edge: .top, spacing: 0) {
                        bar
                    }
            }
            CallTemplate(
                phase: call.phase,
                isMinimized: $call.isMinimized,
                chromeHidesAfter: call.hasVideo ? OngoingCall.chromeWait : nil
            ) {
                CallControls(call.controls) { control in
                    press(control)
                }
            } header: {
                if !call.showsStage {
                    header
                }
            } stage: {
                if call.showsStage {
                    stage
                }
            } notices: {
                notices
            }
            .toolbar {
                if call.canMinimize {
                    ToolbarItem(placement: .navigation) {
                        Button {
                            call.isMinimized = true
                        } label: {
                            Label { Text(verbatim: "Minimize") } icon: { Image(systemName: "chevron.down") }
                        }
                    }
                }
            }
        }
        .navigationBarBackButtonHidden(!call.isMinimized && call.phase != .ended)
        .onChange(of: call.isClosed) { _, isClosed in
            if isClosed {
                dismiss()
            }
        }
    }

    /// Who the call is with and how it goes, its time running once connected, and that it's end-to-end encrypted.
    private var header: some View {
        CallHeader(
            call.title,
            colorSeed: call.subject.id,
            status: call.status.map { Text(verbatim: $0) },
            connectedSince: call.connectedSince,
            endedAt: call.endedAt,
            note: Label { Text(verbatim: "End-to-end encrypted") } icon: { Image(systemName: "lock.fill") }
        )
    }

    /// Everyone's tile, the person's own last, each over a stand-in for their video.
    private var stage: some View {
        ParticipantGrid(call.others, you: call.you, focused: $focused, yourCorner: $yourCorner) { person in
            ParticipantTile(
                person.name,
                image: person.photo,
                colorSeed: person.id,
                video: person.video,
                isMuted: person.isMuted,
                isSpeaking: person.isSpeaking,
                isPinned: person.id == focused
            ) {
                MediaBackdrop { Color.clear }
            }
        }
    }

    /// How the call goes, where no header says it, and a note while the link is weak.
    @ViewBuilder
    private var notices: some View {
        if call.showsStage, let status = call.status {
            InlineNotice(status)
        }
        if let notice = call.notice {
            InlineNotice(notice, systemImage: "wifi.exclamationmark")
        }
    }

    /// The call made small: a tap goes back to it, and End ends it.
    private var bar: some View {
        OngoingBar(
            String("Return to call"),
            systemImage: call.hasVideo ? "video.fill" : "phone.fill",
            since: call.connectedSince,
            stop: BarAction(Text(verbatim: "End call"), systemImage: "phone.down.fill", role: .destructive) {
                press(.end)
            }
        ) {
            call.isMinimized = false
        }
    }

    /// Does what `control` asks now.
    private func press(_ control: CallControls.Control) {
        call.press(control, at: .now)
    }
}

#Preview("Call") {
    PagePreview(.call) { (state: CallState) in
        CallPage(state: state)
    }
}
