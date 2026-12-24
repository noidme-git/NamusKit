import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// A conversation's rules, without drawing it: its items in runs, by day, under the unread divider; sending,
/// replying, editing, recording and trying again; who's named where; a group's read-only composer and a stranger's
/// warning; and each state's phase.
@MainActor
struct ChatThreadTests {
    private let now = SampleChats.moment

    /// India's calendar, so the days the items fall on don't move with the machine's time zone.
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata") ?? .gmt
        return calendar
    }()

    private func runs(_ thread: ChatThread) -> [String: RunPosition] {
        var runs: [String: RunPosition] = [:]
        for row in thread.rows(in: Self.calendar) {
            if case .message(let message, let run) = row.kind {
                runs[message.id] = run
            }
        }
        return runs
    }

    private func message(_ id: String, in thread: ChatThread) throws -> SampleMessage {
        try #require(thread.messages.first { $0.id == id })
    }

    @Test("A one-to-one conversation opens with its security note, then each day's items under the day")
    func days() {
        let rows = ChatThread(.oneToOne, now: now).rows(in: Self.calendar)
        let kinds = rows.map { row -> String in
            switch row.kind {
            case .notice: "notice"
            case .day: "day"
            case .unread: "unread"
            case .message(let message, _): message.id
            }
        }
        #expect(kinds == [
            "notice", "day", "m1", "m2", "m3", "m4", "m5", "m5b",
            "day", "m6", "m7", "m8", "m9", "m10", "m11", "m12", "m13", "m14", "m15", "m16", "m17"
        ])
        #expect(Set(rows.map(\.id)).count == rows.count, "every row has its own identity")
    }

    @Test("Items from one author a few minutes apart run together; another author, a day or a long gap breaks the run")
    func runsOfItems() {
        let runs = runs(ChatThread(.oneToOne, now: now))
        #expect(runs["m1"] == .alone, "the next item is the person's own")
        #expect(runs["m3"] == .first)
        #expect(runs["m4"] == .last)
        #expect(runs["m5b"] == .alone, "a new day follows it")
        #expect(runs["m6"] == .first)
        #expect(runs["m7"] == .last)
        #expect([runs["m9"], runs["m10"], runs["m13"], runs["m14"]] == [.first, .middle, .middle, .last])
        #expect([runs["m15"], runs["m16"], runs["m17"]] == [.first, .middle, .last])
        let group = self.runs(ChatThread(.group, now: now))
        #expect([group["g1"], group["g2"]] == [.first, .last])
        #expect(group["g6"] == .alone)
    }

    @Test("The unread divider stands before the first unread item, counts what's unread, and breaks the run")
    func unreadDivider() throws {
        let thread = ChatThread(.unread, now: now)
        let rows = thread.rows(in: Self.calendar)
        let divider = try #require(rows.firstIndex { $0.id == thread.opening })
        #expect(rows[divider].kind == .unread(3))
        #expect(rows[divider + 1].id == "m12")
        #expect(thread.unreadCount == 3)
        #expect(runs(thread)["m11"] == .last)
        #expect(runs(thread)["m12"] == .first)
        #expect(ChatThread(.oneToOne, now: now).opening == nil, "with nothing unread it opens at the newest")
    }

    @Test("Sending adds the draft as the person's newest item, still sending, and empties the field; a reply quotes")
    func sending() throws {
        var thread = ChatThread(.replying, now: now)
        #expect(thread.composing == .replying("m9"))
        #expect(thread.draft == "Meet at the north gate?")
        thread.perform(.send, at: now)
        let sent = try #require(thread.messages.last)
        #expect(sent.isMine)
        #expect(sent.content == .text("Meet at the north gate?"))
        #expect(sent.status == .pending)
        #expect(sent.replyTo == "m9")
        #expect(thread.draft.isEmpty)
        #expect(thread.composing == .writing)

        let count = thread.messages.count
        thread.draft = "   "
        thread.perform(.send, at: now)
        #expect(thread.messages.count == count, "nothing but spaces sends nothing")
    }

    @Test("Editing puts an item's words in the field, and Save puts them back marked edited, in its place")
    func editing() throws {
        var thread = ChatThread(.oneToOne, now: now)
        thread.perform(.edit("m15"), at: now)
        #expect(thread.composing == .editing("m15"))
        #expect(thread.draft == "On my way")
        #expect(thread.sendMode == .save)
        thread.draft = "On my way, ten minutes away"
        let count = thread.messages.count
        thread.perform(.send, at: now)
        let edited = try message("m15", in: thread)
        #expect(edited.content == .text("On my way, ten minutes away"))
        #expect(edited.flags.contains(.edited))
        #expect(thread.messages.count == count)

        var other = ChatThread(.oneToOne, now: now)
        other.perform(.edit("m6"), at: now)
        #expect(other.composing == .writing, "only the person's own words can be edited")
        var editing = ChatThread(.editing, now: now)
        editing.perform(.cancelComposing, at: now)
        #expect(editing.composing == .writing)
        #expect(editing.draft.isEmpty, "leaving an edit leaves nothing of it in the field")
    }

    @Test("The send button records with nothing written, sends with words, and saves while editing")
    func sendMode() {
        var thread = ChatThread(.oneToOne, now: now)
        #expect(thread.sendMode == .record)
        thread.draft = "Hello"
        #expect(thread.sendMode == .send)
        #expect(ChatThread(.editing, now: now).sendMode == .save)
    }

    @Test("Try Again sends a failed item again; nothing else is sent twice")
    func retrying() throws {
        var thread = ChatThread(.oneToOne, now: now)
        thread.perform(.retry("m16"), at: now)
        #expect(try message("m16", in: thread).status == .pending)
        thread.perform(.retry("m15"), at: now)
        #expect(try message("m15", in: thread).status == .sent, "an item that went needs no retry")
    }

    @Test("A failed offer isn't sent again with one person, who makes it again; in a group it is")
    func retryingAnOffer() throws {
        func thread(_ id: String) -> ChatThread {
            var chat = SampleChats.chat(id, at: now)
            chat.messages = [SampleMessage(
                id: "o", author: nil, date: now, content: .offer(SampleOfferStep(offer: "o", .make, amount: 2_000)),
                status: .failed
            )]
            return ChatThread(chat)
        }
        var direct = thread(SampleChats.featured.id)
        direct.perform(.retry("o"), at: now)
        #expect(try message("o", in: direct).status == .failed)

        var group = thread("g201")
        group.perform(.retry("o"), at: now)
        #expect(try message("o", in: group).status == .pending)
    }

    @Test("A recording sends as a voice message of its length; deleting it sends nothing")
    func recording() throws {
        var thread = ChatThread(.recording, now: now)
        guard case .recording(let since, let isLocked) = thread.composing else {
            Issue.record("the recording state records")
            return
        }
        #expect(isLocked)
        let count = thread.messages.count
        thread.perform(.sendRecording, at: since.addingTimeInterval(12.4))
        let sent = try #require(thread.messages.last)
        #expect(sent.content == .voice(length: .seconds(12)))
        #expect(sent.status == .pending)
        #expect(thread.messages.count == count + 1)
        #expect(thread.composing == .writing)

        var discarded = ChatThread(.recording, now: now)
        discarded.perform(.discardRecording, at: now)
        #expect(discarded.messages.count == count)
        #expect(discarded.composing == .writing)

        var held = ChatThread(.oneToOne, now: now)
        held.perform(.startRecording, at: now)
        #expect(held.composing == .recording(since: now, isLocked: false))
        held.perform(.lockRecording, at: now)
        #expect(held.composing == .recording(since: now, isLocked: true))
    }

    @Test("A group names who wrote each item and who's in it; a one-to-one names no one but the title")
    func senders() {
        let group = ChatThread(.group, now: now)
        #expect(group.author(of: "g3")?.id == "c103")
        #expect(group.author(of: "g5") == nil, "the person's own items name no one")
        #expect(group.subtitle == "Farhan, Priya, Devika, Joseph, You")
        #expect(group.typistName == "Joseph")
        let person = ChatThread(.oneToOne, now: now)
        #expect(person.author(of: "m1") == nil)
        #expect(person.subtitle == nil)
        #expect(person.typistName == nil)
        #expect(ChatThread(.typing, now: now).typistName == "Priya")
    }

    @Test("A group only its admins write to says why in the composer's place; a stranger's conversation warns")
    func restrictions() {
        #expect(ChatThread(.readOnly, now: now).readOnlyReason == "Only admins can send messages to this group")
        #expect(ChatThread(.oneToOne, now: now).readOnlyReason == nil)
        #expect(ChatThread(.stranger, now: now).isStranger)
        #expect(!ChatThread(.oneToOne, now: now).isStranger)
    }

    @Test("A conversation holding a call starts no second one, until the person closes the call once it's over")
    func oneCallAtATime() throws {
        let chat = SampleChats.chat(SampleChats.featured.id, at: now)
        var thread = ChatThread(chat)
        #expect(thread.canStartCall)
        thread.startCall(hasVideo: false)
        let call = try #require(thread.call)
        #expect(call.party == thread.party)
        #expect(!call.hasVideo)
        #expect(thread.isInCall)
        #expect(!thread.canStartCall)
        thread.startCall(hasVideo: true)
        #expect(thread.call == call, "a second call never takes the place of one going on")
        thread.call?.press(.end, at: now)
        #expect(!thread.canStartCall, "over, the call is still the person's to close")
        thread.call?.press(.close, at: now)
        #expect(!thread.isInCall)
        #expect(thread.canStartCall)
        thread.startCall(hasVideo: true)
        #expect(thread.call?.hasVideo == true)
        #expect(ChatThread(.group, now: now).canStartCall)
    }

    @Test("Made small, the call sits over its conversation as the person left it: what they sent, no unread line")
    func callOverItsConversation() throws {
        var thread = ChatThread(.oneToOne, now: now)
        thread.draft = "Calling you now"
        thread.perform(.send, at: now)
        thread.startCall(hasVideo: false)
        thread.call?.isMinimized = true
        #expect(thread.call?.isMinimized == true)
        #expect(thread.messages.last?.content == .text("Calling you now"))
        #expect(thread.messages.contains { $0.id == "m17" }, "the person's own last items stay")
        #expect(thread.opening == nil)
        #expect(!thread.rows(in: Calendar(identifier: .gregorian)).contains { $0.id == ChatThread.unreadRow })
        #expect(!thread.canStartCall)
        thread.startCall(hasVideo: true)
        #expect(thread.call?.hasVideo == false, "calls are refused while one is live")
        #expect(thread.call?.isMinimized == true)
    }

    @Test("Each state is shown in its phase; a failed load loads again", arguments: [
        (ConversationState.oneToOne, ContentPhase.loaded),
        (.group, .loaded),
        (.unread, .loaded),
        (.empty, .empty),
        (.offline, .offline(lastUpdated: SampleChats.moment.addingTimeInterval(-5 * 60))),
        (.failed, .failed),
        (.loading, .loading)
    ])
    func phases(state: ConversationState, phase: ContentPhase) {
        var thread = ChatThread(state, now: now)
        #expect(thread.phase == phase)
        thread.perform(.reload, at: now)
        if state == .failed {
            #expect(thread.phase == .loaded)
        }
    }
}
