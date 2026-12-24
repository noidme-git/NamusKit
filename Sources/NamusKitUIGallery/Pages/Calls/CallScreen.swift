import NamusKitUI
import SwiftUI

/// One call's screen, over the call its owner keeps: on a voice call with one person, who it's with and how it goes,
/// its time running once connected; on a call with video or in a group, everyone's tile, the person's own last, with
/// how the call goes over them; a note while the link is weak; and the controls, which answer or decline a call ringing
/// here, turn the speaker, the camera and the microphone, and end it. Once it's over, Close closes it and Call Again
/// rings again.
///
/// Where `offersMinimize`, as where a conversation holds the call and shows its bar, Minimize makes the call small; the
/// owner then takes the screen away. While the call goes on, the screen hides Back, so nothing leaves it but its own
/// controls, and a call is never dropped on the way out.
///
/// It fills the call template with a ``CallHeader``, a ``ParticipantGrid`` of ``ParticipantTile``s, ``InlineNotice``s
/// and ``CallControls``. The template never draws its own small call: the owner takes the screen away instead.
struct CallScreen: View {
    @Binding private var call: OngoingCall
    private let offersMinimize: Bool

    /// The person shown large on a call with video or in a group.
    @State private var focused: OngoingCall.Participant.ID?
    /// The corner the person's own tile rests in on a call with one person.
    @State private var yourCorner = ScreenCorner.bottomTrailing

    /// The screen of `call`, which its controls change, offering Minimize where `offersMinimize`.
    init(call: Binding<OngoingCall>, offersMinimize: Bool) {
        _call = call
        self.offersMinimize = offersMinimize
    }

    var body: some View {
        CallTemplate(phase: call.phase, chromeHidesAfter: call.hasVideo ? OngoingCall.chromeWait : nil) {
            CallControls(call.controls) { control in
                call.press(control, at: .now)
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
            if offersMinimize, call.canMinimize {
                ToolbarItem(placement: .navigation) {
                    Button {
                        call.isMinimized = true
                    } label: {
                        Label { Text(verbatim: "Minimize") } icon: { Image(systemName: "chevron.down") }
                    }
                }
            }
        }
        .navigationBarBackButtonHidden(call.isLive)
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
}
