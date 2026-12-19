import SwiftUI

/// A conversation with one person or a group: its items by day, in runs from one author, under its notes, opened at
/// the first unread item under the line that counts them; who's typing at its foot; the person or group in the
/// navigation bar; a warning in a stranger's conversation; and the composer, which replies, edits, records a voice
/// message, or says why the person can't write. Selecting items puts Delete, which asks first, in the composer's
/// place. The bar's buttons start a video or a voice call, and the person or group in it opens their info. A photo or
/// a video opens the conversation's photos and videos full screen, at the one tapped; a photo seen once opens alone.
///
/// It fills a ``ChatScreen`` with a ``PersonTitle``, a ``Banner`` in the bar style and an ``EmptyState`` for none; the
/// screen draws the items, the composer, the selection and the jump back to the newest. The full screen is a
/// ``ChatMediaPage``.
struct ConversationPage: View {
    @State private var thread: ChatThread
    @State private var showsStrangerNote = true
    /// The call the person started from the bar; nil while they haven't.
    @State private var call: StartedCall?
    /// Whether the person opened the info of who the conversation is with.
    @State private var showsInfo = false
    /// The photos and videos shown full screen; nil while none are.
    @State private var viewing: ChatMedia?

    /// The conversation in `state`, at `now`.
    init(state: ConversationState, now: Date = .now) {
        _thread = State(initialValue: ChatThread(state, now: now))
    }

    /// The conversation `chat`, as the inbox opens it, or under a call made small where `isInCall`.
    init(chat: SampleChat, isInCall: Bool = false) {
        _thread = State(initialValue: ChatThread(chat, isInCall: isInCall))
    }

    var body: some View {
        ChatScreen(thread: $thread) {
            header
        } banners: {
            if thread.isStranger {
                Banner(
                    String("Not in your contacts"),
                    message: Text(verbatim: "Check who this is before you share anything or send money."),
                    systemImage: "person.crop.circle.badge.questionmark",
                    tone: .warning,
                    isPresented: $showsStrangerNote
                )
                .bannerStyle(.bar)
            }
        } empty: {
            EmptyState(
                Text(verbatim: "No messages yet"),
                systemImage: "message",
                description: Text(verbatim: "Send a message to start the conversation.")
            )
        } open: { id in
            viewing = ChatMedia(messages: thread.messages, opening: id)
        }
        .navigationTitle(Text(verbatim: thread.subject.title))
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { call = .video } label: {
                    Label { Text(verbatim: "Video call") } icon: { Image(systemName: "video") }
                }
                .disabled(!thread.canStartCall)
                Button { call = .voice } label: {
                    Label { Text(verbatim: "Voice call") } icon: { Image(systemName: "phone") }
                }
                .disabled(!thread.canStartCall)
            }
        }
        .navigationDestination(item: $call) { call in
            CallPage(calling: thread.subject, hasVideo: call == .video)
        }
        .navigationDestination(isPresented: $showsInfo) {
            InfoPage(subject: thread.subject, isInCall: thread.isInCall)
        }
        .presentsFullScreen(isPresented: Binding { viewing != nil } set: { if !$0 { viewing = nil } }) {
            viewing = nil
        } content: {
            if let viewing {
                ChatMediaPage(media: viewing) { action in
                    thread.perform(action, at: .now)
                }
            }
        }
    }

    /// The person, with whether they're around or typing; or the group, with who's in it or who's typing.
    @ViewBuilder
    private var header: some View {
        switch thread.subject {
        case .person(let contact):
            PersonTitle(
                contact.title,
                image: contact.photo,
                colorSeed: contact.id,
                presence: thread.typing == nil ? contact.presence : .composing(.text)
            ) {
                showsInfo = true
            }
        case .group(let group):
            let line = thread.typistName.map { "\($0) is typing…" } ?? thread.subtitle ?? ""
            PersonTitle(group.name, colorSeed: group.id, subtitle: Text(verbatim: line)) {
                showsInfo = true
            }
        }
    }
}

#Preview("Conversation") {
    PagePreview(.conversation) { (state: ConversationState) in
        ConversationPage(state: state)
    }
}
