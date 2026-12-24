import NamusKitUI
import SwiftUI

/// A conversation as it opens where nothing else keeps it, as the gallery and a call made small open it: the page keeps
/// the conversation itself, and draws the ``ConversationScreen`` with it. The inbox and the search open the screen with
/// the conversation they keep instead, so what's done in it is theirs.
struct ConversationPage: View {
    @State private var thread: ChatThread

    /// The conversation in `state`, at `now`. The state sets the page up once, as it opens; the shell draws a state it
    /// switches to afresh, with `.id(state)`.
    init(state: ConversationState, now: Date = .now) {
        _thread = State(initialValue: ChatThread(state, now: now))
    }

    /// The conversation `thread` as it stands, such as one holding a call made small. The value seeds the page once,
    /// as it opens: from then on the page keeps the conversation, and a later `thread` is never read.
    init(thread: ChatThread) {
        _thread = State(initialValue: thread)
    }

    var body: some View {
        ConversationScreen(thread: $thread)
    }
}

/// A conversation with one person or a group, as every page that shows one draws it, with the conversation as whoever
/// opened it keeps it: its items by day, in runs from one author, under its notes, opened at the first unread item
/// under the line that counts them; who's typing at its foot; the person or group in the navigation bar; a warning in a
/// stranger's conversation; and the composer, which replies, edits, records a voice message, or says why the person
/// can't write. Selecting items puts Delete, which asks first, in the composer's place. The bar's buttons start a video
/// or a voice call, and the person or group in it opens their info. A photo or a video opens the conversation's photos
/// and videos full screen, at the one tapped; a photo seen once opens alone. The composer's attach offers photos and
/// videos, which open the screen to send them, as if the system's picker had handed two new ones over, and a location,
/// which opens the place picker; what they send comes in as the person's newest.
///
/// A call started here is the conversation's own: its screen comes over the conversation, and made small, it's a bar
/// over the conversation's items that goes back to it or ends it. While it's the conversation's, the conversation
/// starts no other call and hides Back, so leaving never drops it; the person ends it, then closes it.
///
/// It fills a ``ChatScreen`` with a ``PersonTitle``, ``Banner``s in the bar style, an ``OngoingBar`` for the call made
/// small and an ``EmptyState`` for none; the screen draws the items, the composer, the selection, the jump back to
/// the newest and the full screen. The call's screen is a ``CallScreen``, the send screen a ``MediaSendPage`` and the
/// picker a ``PlacePickerPage``.
struct ConversationScreen: View {
    /// How many photos and videos the sample's picker hands over each time.
    private static let pickCount = 2

    @Binding private var thread: ChatThread
    @State private var showsStrangerNote = true
    /// Whether the person opened the info of who the conversation is with.
    @State private var showsInfo = false
    /// Whether attach is asking what to share.
    @State private var asksWhatToAttach = false
    /// What the person is attaching; nil while they aren't.
    @State private var attaching: ChatAttachment?
    /// How many photos and videos the person sent from the sample's picker, so each pick hands over new ones.
    @State private var pickedCount = 0

    /// The conversation `thread`, kept by whoever opened it: everything done here changes it, so it's there as the
    /// person left it when the conversation opens again.
    init(thread: Binding<ChatThread>) {
        _thread = thread
    }

    var body: some View {
        ChatScreen(thread: $thread) {
            header
        } banners: {
            callBar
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
        } onAttach: {
            asksWhatToAttach = true
        }
        .navigationTitle(Text(verbatim: thread.subject.title))
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { thread.startCall(hasVideo: true) } label: {
                    Label { Text(verbatim: "Video call") } icon: { Image(systemName: "video") }
                }
                .disabled(!thread.canStartCall)
                Button { thread.startCall(hasVideo: false) } label: {
                    Label { Text(verbatim: "Voice call") } icon: { Image(systemName: "phone") }
                }
                .disabled(!thread.canStartCall)
            }
        }
        .navigationBarBackButtonHidden(thread.isInCall)
        .navigationDestination(isPresented: showsCall) {
            if let call = Binding($thread.call) {
                CallScreen(call: call, offersMinimize: true)
            }
        }
        .navigationDestination(isPresented: $showsInfo) {
            InfoPage(subject: thread.subject, isInCall: thread.isInCall)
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
                MediaSendPage(send: MediaSend(picked: picked, to: thread.subject)) { contents in
                    pickedCount += Self.pickCount
                    thread.send(contents, at: .now)
                }
            }
        }
        .sheet(isPresented: isAttaching(.place)) {
            NavigationStack {
                PlacePickerPage { content in
                    thread.send([content], at: .now)
                }
            }
        }
    }

    /// Whether the call's screen shows over the conversation, as the navigation reads and closes it: leaving it any
    /// other way than its controls makes a call that goes on small, and closes one that's over.
    private var showsCall: Binding<Bool> {
        Binding { thread.call?.showsScreen ?? false } set: { isShown in
            if !isShown {
                thread.call?.leave()
            }
        }
    }

    /// The call made small: a tap goes back to it, and End ends it.
    @ViewBuilder
    private var callBar: some View {
        if let call = thread.call, call.isMinimized {
            OngoingBar(
                String("Return to call"),
                systemImage: call.hasVideo ? "video.fill" : "phone.fill",
                since: call.connectedSince,
                stop: BarAction(Text(verbatim: "End call"), systemImage: "phone.down.fill", role: .destructive) {
                    thread.call?.press(.end, at: .now)
                }
            ) {
                thread.call?.isMinimized = false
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

    /// What the sample's picker hands over: photos and videos none of the person's earlier picks held.
    private var picked: [GalleryItem] {
        MediaSend.picked(Self.pickCount, after: pickedCount)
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
