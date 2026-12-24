import Foundation
import NamusKitUI
import SwiftUI

/// One conversation as its page keeps it: who it's with, its items oldest first, what the person is writing and what
/// the composer is doing, the items ticked, each voice message's player, the offer being countered, the call the
/// person started from it, and the pictures its sample picker has handed over. A value its page keeps, or the list it
/// opens from, through the page's binding; every send, reply, edit, reaction, vote, offer, recording, deletion and
/// opening goes through ``perform(_:at:)``, a call starts through ``startCall(hasVideo:)``, a pick goes through
/// ``sendPicked(_:at:)``, and what the timeline shows is worked out from it.
struct ChatThread: Equatable {
    /// How far apart two items from one author may be and still run together.
    static let runGap: TimeInterval = 10 * 60
    /// How many photos and videos the sample's picker hands over each time.
    static let pickCount = 2
    /// The unread divider's identity in the timeline, where it opens while anything is unread.
    static let unreadRow = "unread"

    /// Who the conversation is with.
    let party: SampleChatParty
    /// Its items, oldest first.
    private(set) var messages: [SampleMessage]
    /// What the person is writing.
    var draft: String
    /// What the composer is doing.
    private(set) var composing = ChatComposing.writing
    /// The items ticked while selecting.
    private(set) var selection: Set<String> = []
    /// Whether the person is selecting items.
    private(set) var isSelecting = false
    /// Whether Delete is asking before it deletes the items ticked.
    private(set) var isAskingToDelete = false
    /// The item whose offer the person is countering, while the sheet asks for their amount; nil while they aren't.
    private(set) var counteredItem: String?
    /// The first item the person hadn't read as they last opened it, where the line that counts what they hadn't
    /// sits; nil where they'd read everything.
    private(set) var firstUnread: String?
    /// Who's writing now; nil while nobody is.
    let typing: String?
    /// Whether only the group's admins may write.
    let isReadOnly: Bool
    /// The last call the person started from the conversation: going on, full size or made small, or over until they
    /// close it; nil before any. Its screen and its bar change it through a binding; ``startCall(hasVideo:)`` starts
    /// one, and only once the last is closed.
    var call: OngoingCall?
    /// Each voice message's player, by its item.
    private(set) var voices: [String: ChatVoice] = [:]
    /// Who wrote each item the person deleted, so a quote of one still names its author.
    private(set) var removedAuthors: [String: String?] = [:]
    /// The notes over its items: by default what a conversation with its party says, such as who made a group.
    var notes: [ChatNote]
    /// What its items may answer from outside the conversation, such as a match's voice prompt, by identity: a reply
    /// to one is a comment on it.
    var outsideItems: [String: QuoteSummary] = [:]
    /// The load's phase, before the items decide whether there's anything to show.
    private(set) var loadPhase = ContentPhase.loaded
    private var sentCount = 0
    /// How many photos and videos the sample's picker has handed over for the person to send, so each pick hands over
    /// new ones for as long as the conversation is kept.
    private var pickedCount = 0

    /// The conversation `chat`, opened at its first unread item.
    init(_ chat: SampleChat) {
        party = chat.party
        messages = chat.messages
        draft = chat.draft ?? ""
        firstUnread = chat.firstUnread
        typing = chat.typing
        isReadOnly = chat.isReadOnly
        notes = Self.notes(for: chat.party)
    }

    /// The conversation in `state`, at `now`.
    init(_ state: ConversationState, now: Date) {
        self.init(Self.chat(for: state, at: now))
        switch state {
        case .replying:
            composing = .replying("m9")
            draft = "Meet at the north gate?"
        case .editing:
            composing = .editing("m15")
            draft = "On my way, ten minutes away"
        case .recording:
            composing = .recording(since: now.addingTimeInterval(-12), isLocked: true)
        case .selecting:
            isSelecting = true
            selection = ["m6", "m11"]
        case .offline:
            loadPhase = .offline(lastUpdated: now.addingTimeInterval(-5 * 60))
        case .failed:
            loadPhase = .failed
        case .loading:
            loadPhase = .loading
        case .oneToOne, .group, .unread, .typing, .readOnly, .stranger, .empty:
            break
        }
    }

    /// The conversation a state shows: the group's, the volunteers' that only admins write to, a stranger's, the
    /// featured person's as the inbox meets it with three unread, or with everything read and the person's own three
    /// answers at its end.
    private static func chat(for state: ConversationState, at now: Date) -> SampleChat {
        var chat = SampleChats.chat(SampleChats.featured.id, at: now)
        switch state {
        case .group: return SampleChats.chat("g201", at: now)
        case .readOnly: return SampleChats.chat("g203", at: now)
        case .stranger: return SampleChats.chat("c110", at: now)
        case .unread: return chat
        case .empty: chat.messages = []
        case .oneToOne, .typing, .replying, .editing, .recording, .selecting, .offline, .failed, .loading:
            chat.messages = SampleChats.Messages(now: now).featured(upTo: "m17")
        }
        chat.firstUnread = nil
        chat.typing = state == .typing ? SampleChats.featured.id : nil
        return chat
    }

    /// Opens the conversation again, as a list does each time the person opens it: the unread line goes over
    /// `firstUnread`, the first item they haven't read since, and nil opens it at the newest; the rest stays as left.
    mutating func reopen(unreadFrom firstUnread: String?) {
        self.firstUnread = firstUnread
    }

    /// Whether a call the person started from the conversation is still theirs to see through: going on, or over and
    /// not yet closed. While it is, the conversation starts no other call, and nothing leaves the conversation.
    var isInCall: Bool {
        call.map { !$0.isClosed } ?? false
    }

    /// Whether the person may start a call from the conversation: not while one is going on, nor before they close
    /// the last.
    var canStartCall: Bool {
        !isInCall
    }

    /// Starts a call with who the conversation is with, the person's camera on where `hasVideo`; refused while
    /// ``canStartCall`` is false, so a second call never takes the place of one going on.
    mutating func startCall(hasVideo: Bool) {
        guard canStartCall else { return }
        call = OngoingCall(calling: party, hasVideo: hasVideo)
    }

    /// Whether the person may change the words of `message`: their own, in words alone.
    static func canEdit(_ message: SampleMessage) -> Bool {
        guard message.isMine, case .text = message.content else { return false }
        return true
    }

    /// Does what `action` asks, at `date`, and returns the full screen it opens, for the page to show: the
    /// conversation's photos and videos at the one opened, or a photo seen once, alone. A photo seen once is marked
    /// opened only once the full screen holds it, so it shows once, then it's used up. Nil for every other action,
    /// and for a picture the conversation doesn't hold, or a photo seen once already opened.
    @discardableResult
    mutating func perform(_ action: ChatAction, at date: Date) -> ChatMedia? {
        switch action {
        case .send, .sendItem, .cancelComposing, .reply, .edit: compose(action, at: date)
        case .makeOffer, .respond, .counter, .cancelCounter: negotiate(action, at: date)
        case .retry, .tapReaction, .vote, .startTransfer, .cancelTransfer, .retryTransfer: change(action)
        case .startRecording, .lockRecording, .sendRecording, .discardRecording: record(action, at: date)
        case .select, .toggleSelection, .endSelecting, .delete: select(action)
        case .deleteSelected, .confirmDeletion, .cancelDeletion: delete(action)
        case .play, .pause, .seek, .rate: play(action)
        case .reload:
            if loadPhase == .failed {
                loadPhase = .loaded
            }
        case .open(let id, let index):
            return open(id, at: index)
        }
        return nil
    }

    /// Sends `contents`, made somewhere else, such as what the send screen or the place picker hands back, as the
    /// person's newest items, in order; an offer's step among them is never sent, as ``ChatAction/sendItem(_:)`` says.
    mutating func send(_ contents: [SampleMessageContent], at date: Date) {
        for content in contents {
            perform(.sendItem(content), at: date)
        }
    }

    /// What the sample's picker hands over next, as if the system's picker had: ``pickCount`` photos and videos none of
    /// the person's earlier picks in this conversation held.
    var nextPick: [GalleryItem] {
        MediaSend.picked(Self.pickCount, after: pickedCount)
    }

    /// Sends `contents`, which the send screen made from ``nextPick``, as the person's newest items, in order, and
    /// moves the picker past that pick, so the next one hands over new pictures.
    mutating func sendPicked(_ contents: [SampleMessageContent], at date: Date) {
        pickedCount += Self.pickCount
        send(contents, at: date)
    }
}

/// What people do to the conversation, each kind of action in its own part.
extension ChatThread {
    /// Sends, replies, edits and stops either.
    private mutating func compose(_ action: ChatAction, at date: Date) {
        switch action {
        case .send:
            send(at: date)
        case .sendItem(let content):
            // An offer's step goes only through the offer actions, which check it against the conversation's offers.
            if case .offer = content { return }
            append(content, replyingTo: nil, at: date)
        case .cancelComposing:
            if case .editing = composing {
                draft = ""
            }
            composing = .writing
        case .reply(let id):
            compose(.cancelComposing, at: date)
            composing = .replying(id)
        case .edit(let id):
            guard let message = messages.first(where: { $0.id == id }), Self.canEdit(message),
                  case .text(let words) = message.content else { return }
            composing = .editing(id)
            draft = words
        default:
            break
        }
    }

    /// Sends the draft as the person's newest item, quoting what it answers, or saves it over the item being edited,
    /// marked edited; nothing but spaces sends nothing.
    private mutating func send(at date: Date) {
        let words = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        switch composing {
        case .editing(let id):
            update(id) { message in
                message.content = .text(words)
                message.flags.insert(.edited)
            }
        case .replying(let id):
            append(.text(words), replyingTo: id, at: date)
        case .writing, .recording:
            append(.text(words), replyingTo: nil, at: date)
        }
        draft = ""
        composing = .writing
    }

    /// Makes an offer, answers one from its card, and counters one with the amount the sheet sends: each a step of its
    /// own, as the person's newest item, where the offer takes it. Counter asks for the amount first; the sheet's
    /// closing without one sends nothing.
    private mutating func negotiate(_ action: ChatAction, at date: Date) {
        switch action {
        case .makeOffer(let amount):
            take(SampleOfferStep(offer: nextSentID, .make, amount: amount), at: date)
        case .respond(let id, let answer):
            guard let message = messages.first(where: { $0.id == id }),
                  let step = offers.step(answering: message, with: answer) else { return }
            if answer == .counter {
                counteredItem = id
            } else {
                take(step, at: date)
            }
        case .counter(let amount):
            if let offer = countering {
                take(SampleOfferStep(offer: offer.id, .counter, amount: amount), at: date)
            }
            counteredItem = nil
        case .cancelCounter:
            counteredItem = nil
        default:
            break
        }
    }

    /// Sends `step` as the person's newest item, where its offer takes it from them now.
    private mutating func take(_ step: SampleOfferStep, at date: Date) {
        guard offers.accepts(step, byYou: true) else { return }
        append(.offer(step), replyingTo: nil, at: date)
    }

    /// Changes one item: a retry, a reaction, a vote, or a download.
    private mutating func change(_ action: ChatAction) {
        switch action {
        case .retry(let id):
            update(id) { if $0.status == .failed { $0.status = .pending } }
        case .tapReaction(let id, let reaction):
            update(id) { Self.takeBack(reaction, from: &$0.reactions) }
        case .vote(let id, let option):
            update(id) { message in
                guard case .poll(var poll) = message.content else { return }
                poll.vote(for: option)
                message.content = .poll(poll)
            }
        case .startTransfer(let id), .retryTransfer(let id):
            update(id) { $0.content = Self.content($0.content, transfer: .waiting) }
        case .cancelTransfer(let id):
            update(id) { $0.content = Self.content($0.content, transfer: .cancelled) }
        default:
            break
        }
    }

    /// Starts, locks, sends or throws away a voice message; one sent lasts the whole seconds it ran, one at least.
    private mutating func record(_ action: ChatAction, at date: Date) {
        switch (action, composing) {
        case (.startRecording, _):
            composing = .recording(since: date, isLocked: false)
        case (.lockRecording, .recording(let since, _)):
            composing = .recording(since: since, isLocked: true)
        case (.sendRecording, .recording(let since, _)):
            let seconds = max(1, Int(date.timeIntervalSince(since)))
            append(.voice(length: .seconds(seconds)), replyingTo: nil, at: date)
            composing = .writing
        case (.discardRecording, .recording):
            composing = .writing
        default:
            break
        }
    }

    /// Ticks and unticks items, deletes one on its own, and stops selecting.
    private mutating func select(_ action: ChatAction) {
        switch action {
        case .select(let id):
            isSelecting = true
            selection = [id]
        case .toggleSelection(let id):
            if selection.remove(id) == nil {
                selection.insert(id)
            }
        case .delete(let id):
            remove([id])
        case .endSelecting:
            selection = []
            isSelecting = false
            isAskingToDelete = false
        default:
            break
        }
    }

    /// Asks before deleting the items ticked, then deletes them and stops selecting, or keeps them ticked. The
    /// answer deletes what's ticked whichever way the question closes first, so a dialog that clears its question
    /// before it runs its button still deletes.
    private mutating func delete(_ action: ChatAction) {
        switch action {
        case .deleteSelected:
            isAskingToDelete = !selection.isEmpty
        case .confirmDeletion:
            remove(selection)
            selection = []
            isSelecting = false
            isAskingToDelete = false
        case .cancelDeletion:
            isAskingToDelete = false
        default:
            break
        }
    }

    /// Plays, pauses, moves and speeds up voice messages, one playing at a time.
    private mutating func play(_ action: ChatAction) {
        switch action {
        case .play(let id):
            for (other, voice) in voices where voice.state == .playing {
                voices[other]?.state = .paused
            }
            voices[id, default: ChatVoice()].state = .playing
            voices[id, default: ChatVoice()].isPlayed = true
        case .pause(let id):
            voices[id, default: ChatVoice()].state = .paused
        case .seek(let id, let position):
            voices[id, default: ChatVoice()].position = position
        case .rate(let id, let rate):
            voices[id, default: ChatVoice()].rate = rate
        default:
            break
        }
    }

    /// The full screen that opening the picture at `index` of the item `id` shows: built first, then a photo seen once
    /// in it marked opened, so it's shown before it's used up; nil where the item holds no such picture.
    private mutating func open(_ id: String, at index: Int) -> ChatMedia? {
        guard let media = ChatMedia(mediaItems, opening: id, at: index) else { return nil }
        if media.showing?.access == .viewOnce {
            update(id) { message in
                if case .viewOncePhoto(let picture, isOpened: false) = message.content {
                    message.content = .viewOncePhoto(picture, isOpened: true)
                }
            }
        }
        return media
    }

    /// Deletes the items `ids` for the person, keeping who wrote each, so a quote of one still names its author.
    private mutating func remove(_ ids: Set<String>) {
        for message in messages where ids.contains(message.id) {
            removedAuthors[message.id] = message.author
        }
        messages.removeAll { ids.contains($0.id) }
        selection.subtract(ids)
    }

    /// The identifier the person's next item goes with.
    private var nextSentID: String {
        "sent-\(sentCount + 1)"
    }

    /// Adds `content` as the person's newest item, still sending, answering `quoted`.
    private mutating func append(_ content: SampleMessageContent, replyingTo quoted: String?, at date: Date) {
        let id = nextSentID
        sentCount += 1
        messages.append(SampleMessage(
            id: id, author: nil, date: date, content: content, status: .pending, replyTo: quoted
        ))
    }

    /// Changes the item `id` through `change`, where the conversation holds it.
    private mutating func update(_ id: String, _ change: (inout SampleMessage) -> Void) {
        guard let index = messages.firstIndex(where: { $0.id == id }) else { return }
        change(&messages[index])
    }

    /// `content` with its download at `transfer`, for a video or a file; anything else as it is.
    private static func content(_ content: SampleMessageContent, transfer: TransferState) -> SampleMessageContent {
        switch content {
        case .video(let image, let length, _): .video(image, length: length, transfer: transfer)
        case .document(let name, let detail, _): .document(name: name, detail: detail, transfer: transfer)
        default: content
        }
    }

    /// Takes the person's own `reaction` back from `reactions`, dropping a reaction nobody has left; someone else's
    /// stays as it is, as a tap on it is for seeing who reacted.
    private static func takeBack(_ reaction: ReactionSummary.ID, from reactions: inout [ReactionSummary]) {
        guard let index = reactions.firstIndex(where: { $0.id == reaction }), reactions[index].includesYou else {
            return
        }
        reactions[index].includesYou = false
        reactions[index].count -= 1
        if reactions[index].count <= 0 {
            reactions.remove(at: index)
        }
    }
}
