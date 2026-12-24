import NamusKitUI
import SwiftUI

/// A call on a screen of its own, as the gallery, the calls list and an info open it: the ``CallScreen`` of a call
/// this page keeps, which leaves once the person closes it. Nothing here shows a small call's bar, so the screen
/// offers no Minimize, and it hides Back while the call goes on, so the call is never dropped on the way out.
///
/// In the gallery's minimized state, the call is the one made small in the conversation it was started from: the page
/// is that ``ConversationPage``, the featured person's as its own state opens it, holding the call, with the call's
/// ``OngoingBar`` in its banners. That conversation is the call's owner from then on, as any conversation that starts
/// a call is.
struct CallPage: View {
    private let opening: Opening

    /// The call in `state`, at `now`. The state sets the page up once, as it opens; the shell draws a state it switches
    /// to afresh, with `.id(state)`.
    init(state: CallPageState, now: Date = .now) {
        let call = OngoingCall(state, now: now)
        guard state == .minimized else {
            opening = .alone(call)
            return
        }
        var conversation = ChatThread(.oneToOne, now: now)
        conversation.call = call
        opening = .inConversation(conversation)
    }

    /// A call the person makes to `subject`, from the calls list or an info, with their camera on where `hasVideo`.
    /// The values seed the page once, as it opens: from then on the page keeps the call, and later values are never
    /// read.
    init(calling subject: SampleChatSubject, hasVideo: Bool) {
        opening = .alone(OngoingCall(calling: subject, hasVideo: hasVideo))
    }

    var body: some View {
        switch opening {
        case .alone(let call):
            LoneCall(call: call)
        case .inConversation(let conversation):
            ConversationPage(thread: conversation)
        }
    }

    /// What the page opens on: a call on its own screen, or the conversation holding a call made small.
    private enum Opening {
        case alone(OngoingCall)
        case inConversation(ChatThread)
    }
}

/// A call this page keeps, on a screen of its own: it goes once the person closes the call.
private struct LoneCall: View {
    @State private var call: OngoingCall

    @Environment(\.dismiss) private var dismiss

    /// The page of `call`, which seeds it once.
    init(call: OngoingCall) {
        _call = State(initialValue: call)
    }

    var body: some View {
        CallScreen(call: $call, offersMinimize: false)
            .onChange(of: call.isClosed) { _, isClosed in
                if isClosed {
                    dismiss()
                }
            }
    }
}

#Preview("Call") {
    PagePreview(.call) { (state: CallPageState) in
        CallPage(state: state)
    }
}
