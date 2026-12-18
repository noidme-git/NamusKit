import SwiftUI

/// A conversation with one person or a group: its items by day, in runs from one author, under its notes, opened at
/// the first unread item under the line that counts them; who's typing at its foot; the person or group in the
/// navigation bar; a warning in a stranger's conversation; and the composer, which replies, edits, records a voice
/// message, or says why the person can't write. Selecting items puts Delete, which asks first, in the composer's
/// place. The bar's buttons start a video or a voice call, and the person or group in it opens their info.
///
/// It fills the conversation template with ``ChatItem``s in ``Bubble``s, ``InlineNotice``s for its notes, its days and
/// the unread line, a ``TypingIndicator``, a ``PersonTitle``, a ``Banner`` in the bar style, a ``Composer`` with a
/// ``QuoteBar``, a ``RecordingBar`` and a ``SendButton``, an ``ActionBar`` while selecting, a ``JumpButton``, and
/// ``EmptyState``s for none and for a failure.
struct ConversationPage: View {
    @State private var thread: ChatThread
    @State private var asksToDelete = false
    @State private var showsStrangerNote = true
    /// Whether the send button holds the recording, with a finger or locked: it sends it then, and the recording bar
    /// offers no Send of its own.
    @State private var sendButtonRecords = false
    /// The call the person started from the bar; nil while they haven't.
    @State private var call: StartedCall?
    /// Whether the person opened the info of who the conversation is with.
    @State private var showsInfo = false

    @Environment(\.calendar) private var calendar
    @Environment(\.resolvedTheme) private var theme

    /// The conversation in `state`, at `now`.
    init(state: ConversationState, now: Date = .now) {
        _thread = State(initialValue: ChatThread(state, now: now))
    }

    /// The conversation `chat`, as the inbox opens it, or under a call made small where `isInCall`.
    init(chat: SampleChat, isInCall: Bool = false) {
        _thread = State(initialValue: ChatThread(chat, isInCall: isInCall))
    }

    var body: some View {
        let rows = thread.rows(in: calendar)
        let byID = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        ConversationTemplate(
            items: rows.map(\.id),
            unread: thread.opening,
            phase: thread.phase,
            isSelecting: thread.isSelecting
        ) { id, proxy in
            if let row = byID[id] {
                timelineRow(row, proxy: proxy)
            }
        } footer: {
            typing
        } header: {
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
        } composer: {
            composer
        } selectionBar: {
            selectionBar
        } jump: { scrollToNewest in
            JumpButton(newCount: thread.unreadCount) { scrollToNewest() }
        } empty: {
            EmptyState(
                Text(verbatim: "No messages yet"),
                systemImage: "message",
                description: Text(verbatim: "Send a message to start the conversation.")
            )
        } failure: {
            EmptyState(
                failure: Text(verbatim: "Couldn't load this chat"),
                description: Text(verbatim: "Check your connection, then try again.")
            ) {
                perform(.reload)
            }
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
        .confirmationDialog(Text(verbatim: deleteQuestion), isPresented: $asksToDelete, titleVisibility: .visible) {
            Button(String("Delete for Me"), role: .destructive) { perform(.deleteSelected) }
            Button(String("Cancel"), role: .cancel) {}
        }
    }

    /// One row of the timeline: a note, a day, the unread line, or an item, which opens the item it quotes.
    @ViewBuilder
    private func timelineRow(_ row: ChatRow, proxy: ConversationProxy<String>) -> some View {
        switch row.kind {
        case .notice(let words, let systemImage):
            InlineNotice(words, systemImage: systemImage)
                .padding(.vertical, theme.spacing.small)
        case .day(let day):
            InlineNotice(day: day)
                .padding(.vertical, theme.spacing.small)
        case .unread(let count):
            let words: String = count == 1 ? "1 unread message" : "\(count) unread messages"
            InlineNotice(words, style: .band)
                .padding(.vertical, theme.spacing.small)
        case .message(let message, let run):
            ChatItem(
                entry: thread.entry(for: message, run: run),
                onQuoteTap: message.replyTo.map { quoted in { proxy.scroll(to: quoted) } }
            ) { action in
                perform(action)
            }
            .equatable()
        }
    }

    /// Who's writing now, at the timeline's foot, named in a group.
    @ViewBuilder
    private var typing: some View {
        if let typist = thread.typing.map(SampleChats.contact) {
            let words = "\(typist.title) is typing"
            if case .group = thread.subject {
                TypingIndicator(words, author: typist.title, colorSeed: typist.id)
            } else {
                TypingIndicator(words)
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

    /// The field, with what it answers or edits over it; the recording in its place; or why the person can't write.
    private var composer: some View {
        Composer(
            Text(verbatim: "Message"),
            text: $thread.draft,
            readOnlyReason: thread.readOnlyReason.map { Text(verbatim: $0) }
        ) {
            switch thread.composing {
            case .replying(let id):
                QuoteBar(thread.quote(of: id)) { perform(.cancelComposing) }
            case .editing(let id):
                QuoteBar(thread.quote(of: id), kind: .edit) { perform(.cancelComposing) }
            case .writing, .recording:
                EmptyView()
            }
        } recording: {
            if case .recording(let since, let isLocked) = thread.composing {
                RecordingBar(
                    phase: isLocked ? .locked(since: since) : .held(since: since),
                    levels: SampleChats.voiceLevels,
                    onDelete: { perform(.discardRecording) },
                    onSend: sendButtonRecords ? nil : { perform(.sendRecording) }
                )
            }
        } send: {
            SendButton(mode: thread.sendMode) {
                perform(.send)
            } onRecord: { event in
                record(event)
            }
        }
    }

    /// Delete and Cancel, under how many items are ticked.
    private var selectionBar: some View {
        let count = thread.selection.count
        return ActionBar(
            primary: BarAction(
                Text(verbatim: "Delete"), systemImage: "trash", role: .destructive, isEnabled: count > 0
            ) {
                asksToDelete = true
            },
            secondary: BarAction(Text(verbatim: "Cancel")) { perform(.endSelecting) }
        ) {
            Text(verbatim: count == 1 ? "1 selected" : "\(count) selected")
        }
    }

    /// What Delete asks before it deletes.
    private var deleteQuestion: String {
        thread.selection.count == 1 ? "Delete this message?" : "Delete \(thread.selection.count) messages?"
    }

    /// Hands what the send button's recording does to the thread, and notes whether the button holds it.
    private func record(_ event: SendButton.RecordingEvent) {
        switch event {
        case .started:
            sendButtonRecords = true
            perform(.startRecording)
        case .locked:
            perform(.lockRecording)
        case .finished:
            sendButtonRecords = false
            perform(.sendRecording)
        case .cancelled:
            sendButtonRecords = false
            perform(.discardRecording)
        }
    }

    /// Does `action` now.
    private func perform(_ action: ChatAction) {
        thread.perform(action, at: .now)
    }
}

#Preview("Conversation") {
    PagePreview(.conversation) { (state: ConversationState) in
        ConversationPage(state: state)
    }
}
