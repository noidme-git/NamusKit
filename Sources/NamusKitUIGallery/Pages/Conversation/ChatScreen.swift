import NamusKitUI
import SwiftUI

/// A conversation as every conversation page fills its template: the timeline's rows, each item in its author's
/// bubble, an offer as its card; who's typing at its foot; the composer, which replies, edits, comments, records a
/// voice message or says why the person can't write, under the page's own accessory; Delete, which asks first, and
/// Cancel in its place while selecting; the jump back to the newest; a failure with a way to try again; the kit's
/// sheet for the amount an offer's Counter answers with, the amount countered in its field; and the conversation's
/// photos and videos full screen, opened at the one tapped, or a photo seen once alone, once.
///
/// The page brings only what's its own: the title, the banners, a row of its own before the items, the composer's
/// accessory, what shows while nothing has been written, under the conversation's notes, and what the composer's
/// attach offers. Every action goes to the ``ChatThread`` it's given, so the page and its tests share one set of rules:
/// the conversation says what a tap opens, and the screen shows it.
struct ChatScreen<Header: View, Banners: View, Intro: View, Accessory: View, Empty: View>: View {
    @Binding private var thread: ChatThread
    private let intro: ChatScreenIntro<Intro>?
    private let header: Header
    private let banners: Banners
    private let accessory: Accessory
    private let empty: Empty
    private let onAttach: (() -> Void)?

    /// The photos and videos shown full screen; nil while none are.
    @State private var viewing: ChatMedia?

    @Environment(\.calendar) private var calendar
    @Environment(\.resolvedTheme) private var theme

    /// The conversation `thread`, with `intro` as its first row where the page has one, titled by `header`, under
    /// `banners`, with `accessory` over the composer, `empty` under the conversation's notes while nothing has been
    /// written, and `onAttach` for the composer's attach, with none for no attach.
    init(
        thread: Binding<ChatThread>,
        intro: ChatScreenIntro<Intro>? = ChatScreenIntro<EmptyView>?.none,
        @ViewBuilder header: () -> Header,
        @ViewBuilder banners: () -> Banners = { EmptyView() },
        @ViewBuilder accessory: () -> Accessory = { EmptyView() },
        @ViewBuilder empty: () -> Empty,
        onAttach: (() -> Void)? = nil
    ) {
        _thread = thread
        self.intro = intro
        self.header = header()
        self.banners = banners()
        self.accessory = accessory()
        self.empty = empty()
        self.onAttach = onAttach
    }

    var body: some View {
        let rows = thread.rows(in: calendar)
        let byID = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        ConversationTemplate(
            items: ChatScreenLook.items(rows, intro: intro?.id),
            unread: thread.opening,
            phase: ChatScreenLook.phase(thread.phase, hasIntro: intro != nil),
            isSelecting: thread.isSelecting
        ) { id, proxy in
            if let intro, id == intro.id {
                intro.content
            } else if let row = byID[id] {
                timelineRow(row, proxy: proxy)
            }
        } footer: {
            typing
        } header: {
            header
        } banners: {
            banners
        } composer: {
            ChatComposer(thread: thread, draft: $thread.draft, onAttach: onAttach) { action in
                perform(action)
            } accessory: {
                accessory
            }
        } selectionBar: {
            selectionBar
        } jump: { scrollToNewest in
            JumpButton(newCount: thread.unreadCount) { scrollToNewest() }
        } empty: {
            VStack(spacing: theme.spacing.large) {
                ForEach(rows) { row in
                    if case .notice(let words, let systemImage) = row.kind {
                        InlineNotice(words, systemImage: systemImage)
                    }
                }
                empty
            }
        } failure: {
            EmptyState(
                failure: Text(verbatim: "Couldn't load this chat"),
                description: Text(verbatim: "Check your connection, then try again.")
            ) {
                perform(.reload)
            }
        }
        .confirmationDialog(Text(verbatim: deleteQuestion), isPresented: asksToDelete, titleVisibility: .visible) {
            Button(String("Delete for Me"), role: .destructive) { perform(.confirmDeletion) }
            Button(String("Cancel"), role: .cancel) { perform(.cancelDeletion) }
        }
        .offerEntry(
            isPresented: asksForCounter,
            step: .counter,
            currencyCode: thread.countering?.price.currencyCode ?? SampleShop.currency,
            suggested: thread.countering?.price.amount
        ) { amount in
            perform(.counter(amount))
        }
        .presentsFullScreen(isPresented: Binding { viewing != nil } set: { if !$0 { viewing = nil } }) {
            viewing = nil
        } content: {
            if let viewing {
                ChatMediaPage(media: viewing) { action in
                    perform(action)
                }
            }
        }
    }

    /// Whether Delete is asking first, as the conversation keeps it: the question closing any way keeps the items.
    private var asksToDelete: Binding<Bool> {
        Binding { thread.isAskingToDelete } set: { isAsking in
            if !isAsking, thread.isAskingToDelete {
                perform(.cancelDeletion)
            }
        }
    }

    /// Whether the sheet asks for the amount to counter an offer with, as the conversation keeps it: the sheet closing
    /// without sending stops countering.
    private var asksForCounter: Binding<Bool> {
        Binding { thread.countering != nil } set: { isAsking in
            if !isAsking, thread.countering != nil {
                perform(.cancelCounter)
            }
        }
    }

    /// One row of the timeline: a note, a day, the line over the first unread item, or an item in its bubble, which
    /// opens the item it quotes.
    @ViewBuilder
    private func timelineRow(_ row: ChatRow, proxy: ConversationProxy<String>) -> some View {
        switch row.kind {
        case .notice(let words, let systemImage):
            InlineNotice(words, systemImage: systemImage)
        case .day(let day):
            InlineNotice(day: day)
        case .unread(let count):
            let words: String = count == 1 ? "1 unread message" : "\(count) unread messages"
            InlineNotice(words, style: .band)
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
        if let typist = thread.typing.map(thread.contact) {
            let words = "\(typist.title) is typing"
            if thread.party.isGroup {
                TypingIndicator(words, author: typist.title, colorSeed: typist.id)
            } else {
                TypingIndicator(words)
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
                perform(.deleteSelected)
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

    /// Does `action` now, in the conversation, and shows the photos and videos full screen where it opens them.
    private func perform(_ action: ChatAction) {
        if let media = thread.perform(action, at: .now) {
            viewing = media
        }
    }
}

/// A page's own first row in a conversation, before its items, such as a match's: its identity among the timeline's
/// rows, which no row of the conversation's shares, and what it draws.
struct ChatScreenIntro<Content: View> {
    /// Its identity among the timeline's rows.
    let id: String
    /// What it draws.
    let content: Content

    /// The row `id`, drawing `content`.
    init(id: String, @ViewBuilder content: () -> Content) {
        self.id = id
        self.content = content()
    }
}

/// What a conversation's composer offers: pure value code.
enum ChatComposerLook {
    /// Whether the recording bar alone holds the recording `composing` makes, as one the page opened on: the send
    /// button didn't start it (`sendButtonRecords` is false), so it stands by, and never starts a second over it.
    static func barHoldsRecording(_ composing: ChatComposing, sendButtonRecords: Bool) -> Bool {
        composing.isRecording && !sendButtonRecords
    }
}

/// What a conversation's screen lists and shows: pure value code.
enum ChatScreenLook {
    /// The timeline's identities: the page's own first row where it has one, then the conversation's rows.
    static func items(_ rows: [ChatRow], intro: String?) -> [String] {
        (intro.map { [$0] } ?? []) + rows.map(\.id)
    }

    /// What the template shows for a conversation in `phase`: with a row of the page's own, that row even before
    /// anything is written.
    static func phase(_ phase: ContentPhase, hasIntro: Bool) -> ContentPhase {
        hasIntro && phase == .empty ? .loaded : phase
    }
}

/// A conversation's composer, as its pages share it: the field, under what the next item answers, edits or comments on
/// and the page's own accessory, such as suggestions; the recording in the field's place; or why the person can't
/// write. The send button sends, saves an edit, or records while nothing is written, held or locked. A recording the
/// send button didn't start, as one the page opens on, is the recording bar's to send or delete: the send button
/// stands by until it ends. However a recording ends, the send button hears it, so its next tap sends the draft.
struct ChatComposer<Accessory: View>: View {
    private let thread: ChatThread
    @Binding private var draft: String
    private let onAttach: (() -> Void)?
    private let perform: (ChatAction) -> Void
    private let accessory: Accessory

    /// Whether the send button holds the recording, with a finger or locked: it sends it then, and the recording bar
    /// offers no Send of its own.
    @State private var sendButtonRecords = false

    /// The composer of `thread`, writing into `draft`, with attach running `onAttach` where there is one, asking the
    /// page through `perform`, with `accessory` over it.
    init(
        thread: ChatThread,
        draft: Binding<String>,
        onAttach: (() -> Void)? = nil,
        perform: @escaping (ChatAction) -> Void,
        @ViewBuilder accessory: () -> Accessory = { EmptyView() }
    ) {
        self.thread = thread
        _draft = draft
        self.onAttach = onAttach
        self.perform = perform
        self.accessory = accessory()
    }

    var body: some View {
        Composer(
            Text(verbatim: "Message"),
            text: $draft,
            readOnlyReason: thread.readOnlyReason.map { Text(verbatim: $0) },
            onAttach: onAttach
        ) {
            switch thread.composing {
            case .replying(let id):
                QuoteBar(thread.quote(of: id), kind: thread.quoteKind(of: id)) { perform(.cancelComposing) }
            case .editing(let id):
                QuoteBar(thread.quote(of: id), kind: .edit) { perform(.cancelComposing) }
            case .writing, .recording:
                EmptyView()
            }
            accessory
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
            SendButton(mode: thread.sendMode, isRecording: thread.composing.isRecording) {
                perform(.send)
            } onRecord: { event in
                record(event)
            }
            .disabled(ChatComposerLook.barHoldsRecording(thread.composing, sendButtonRecords: sendButtonRecords))
        }
        .onChange(of: thread.composing.isRecording) { _, isRecording in
            if !isRecording {
                sendButtonRecords = false
            }
        }
    }

    /// Hands what the send button's recording does to the page, and notes whether the button holds it.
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
}
