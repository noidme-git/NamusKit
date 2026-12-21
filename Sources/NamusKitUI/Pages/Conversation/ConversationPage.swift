import SwiftUI

/// A conversation with one person or a group: its items by day, in runs from one author, under its notes, opened at
/// the first unread item under the line that counts them; who's typing at its foot; the person or group in the
/// navigation bar; a warning in a stranger's conversation; and the composer, which replies, edits, records a voice
/// message, or says why the person can't write. Selecting items puts Delete, which asks first, in the composer's
/// place. The bar's buttons start a video or a voice call, and the person or group in it opens their info. A photo or
/// a video opens the conversation's photos and videos full screen, at the one tapped; a photo seen once opens alone.
/// The composer's attach offers photos and videos, which open the screen to send them, as if the system's picker had
/// handed two over, and a location, which opens the place picker; what they send comes in as the person's newest.
///
/// It fills a ``ChatScreen`` with a ``PersonTitle``, a ``Banner`` in the bar style and an ``EmptyState`` for none; the
/// screen draws the items, the composer, the selection and the jump back to the newest. The full screen is a
/// ``ChatMediaPage``, the send screen a ``MediaSendPage`` and the picker a ``PlacePickerPage``.
struct ConversationPage: View {
    @State private var thread: ChatThread
    @State private var showsStrangerNote = true
    /// The call the person started from the bar; nil while they haven't.
    @State private var call: StartedCall?
    /// Whether the person opened the info of who the conversation is with.
    @State private var showsInfo = false
    /// The photos and videos shown full screen; nil while none are.
    @State private var viewing: ChatMedia?
    /// Whether attach is asking what to share.
    @State private var asksWhatToAttach = false
    /// What the person is attaching; nil while they aren't.
    @State private var attaching: ChatAttachment?

    /// The conversation in `state`, at `now`. The state sets the page up once, as it opens; the shell draws a state it
    /// switches to afresh, with `.id(state)`.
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
        } onAttach: {
            asksWhatToAttach = true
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
        .confirmationDialog(Text(verbatim: "Share"), isPresented: $asksWhatToAttach, titleVisibility: .visible) {
            Button(String("Photos and Videos")) { attaching = .media }
            Button(String("Location")) { attaching = .place }
            Button(String("Cancel"), role: .cancel) {}
        }
        .presentsFullScreen(isPresented: isAttaching(.media)) {
            attaching = nil
        } content: {
            NavigationStack {
                MediaSendPage(send: MediaSend(picked: MediaSend.picked(2), to: thread.subject)) { contents in
                    send(contents)
                }
            }
        }
        .sheet(isPresented: isAttaching(.place)) {
            NavigationStack {
                PlacePickerPage { content in
                    send([content])
                }
            }
        }
    }

    /// Whether the person is attaching `attachment`, as a presentation reads and closes it.
    private func isAttaching(_ attachment: ChatAttachment) -> Binding<Bool> {
        Binding { attaching == attachment } set: { isShown in
            if !isShown, attaching == attachment {
                attaching = nil
            }
        }
    }

    /// Sends `contents` as the person's newest items, in order.
    private func send(_ contents: [SampleMessageContent]) {
        for content in contents {
            thread.perform(.sendItem(content), at: .now)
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

/// What the conversation's attach offers: photos and videos to send, or a place.
enum ChatAttachment: Equatable {
    case media
    case place
}

#Preview("Conversation") {
    PagePreview(.conversation) { (state: ConversationState) in
        ConversationPage(state: state)
    }
}
