import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// What people do to a conversation's items, without drawing it: reactions, a poll, a photo seen once, downloads,
/// voice messages, quotes, and selecting and deleting.
@MainActor
struct ChatThreadItemTests {
    private let now = SampleChats.moment

    private func message(_ id: String, in thread: ChatThread) throws -> SampleMessage {
        try #require(thread.messages.first { $0.id == id })
    }

    @Test("A tap on a reaction adds the person's own, or takes it back")
    func reacting() throws {
        var thread = ChatThread(.oneToOne, now: now)
        thread.perform(.react("m9", "👍"), at: now)
        #expect(try message("m9", in: thread).reactions.isEmpty, "the person's was the only one")
        thread.perform(.react("m9", "👍"), at: now)
        #expect(try message("m9", in: thread).reactions == [ReactionSummary(.emoji("👍"), count: 1, includesYou: true)])
        thread.perform(.react("m2", "❤️"), at: now)
        #expect(try message("m2", in: thread).reactions == [ReactionSummary(.emoji("❤️"), count: 2, includesYou: true)])
    }

    @Test("A vote moves the person's choice, and choosing it again takes the vote back")
    func voting() throws {
        var thread = ChatThread(.group, now: now)
        thread.perform(.vote("g2", "saturday"), at: now)
        guard case .poll(let poll) = try message("g2", in: thread).content else {
            Issue.record("g2 is a poll")
            return
        }
        #expect(poll.options.map(\.votes) == [3, 0])
        #expect(poll.options.map(\.isChosen) == [true, false])
        thread.perform(.vote("g2", "saturday"), at: now)
        guard case .poll(let after) = try message("g2", in: thread).content else { return }
        #expect(after.options.map(\.votes) == [2, 0])
        #expect(after.total == 2)
    }

    @Test("Selecting ticks items; Delete takes them away, a quote of one says it's gone, and selecting ends")
    func selecting() throws {
        var thread = ChatThread(.selecting, now: now)
        #expect(thread.isSelecting)
        #expect(thread.selection == ["m6", "m11"])
        thread.perform(.toggleSelection("m11"), at: now)
        #expect(thread.selection == ["m6"])
        thread.perform(.deleteSelected, at: now)
        #expect(!thread.messages.contains { $0.id == "m6" })
        #expect(!thread.isSelecting)
        #expect(thread.selection.isEmpty)
        #expect(thread.quote(of: "m6").content == .unavailable, "m8 answered it, and now quotes nothing")

        var fresh = ChatThread(.oneToOne, now: now)
        fresh.perform(.select("m4"), at: now)
        #expect(fresh.isSelecting)
        #expect(fresh.selection == ["m4"])
        fresh.perform(.endSelecting, at: now)
        #expect(!fresh.isSelecting)
        #expect(fresh.selection.isEmpty)
    }

    @Test("A photo to see once opens once; a download starts and stops only when asked, and never finishes by itself")
    func mediaAndFiles() throws {
        var thread = ChatThread(.oneToOne, now: now)
        thread.perform(.openViewOnce("m14"), at: now)
        #expect(try message("m14", in: thread).content == .viewOncePhoto(isOpened: true))
        thread.perform(.startTransfer("m7"), at: now)
        guard case .document(_, _, let transfer) = try message("m7", in: thread).content else { return }
        #expect(transfer == .waiting)
        thread.perform(.cancelTransfer("m10"), at: now)
        guard case .video(_, _, let cancelled) = try message("m10", in: thread).content else { return }
        #expect(cancelled == .cancelled)
        thread.perform(.retryTransfer("m10"), at: now)
        guard case .video(_, _, let again) = try message("m10", in: thread).content else { return }
        #expect(again == .waiting)
    }

    @Test("A voice message plays one at a time, and once played says so")
    func voiceMessages() {
        var thread = ChatThread(.group, now: now)
        #expect(thread.voice("g4") == ChatVoice())
        thread.perform(.play("g4"), at: now)
        #expect(thread.voice("g4").state == .playing)
        #expect(thread.voice("g4").isPlayed)
        thread.perform(.rate("g4", 1.5), at: now)
        #expect(thread.voice("g4").rate == 1.5)
        thread.perform(.pause("g4"), at: now)
        #expect(thread.voice("g4").state == .paused)
    }

    @Test("A quote names its author, or You, and what the item was")
    func quotes() {
        let thread = ChatThread(.oneToOne, now: now)
        let link = thread.quote(of: "m6")
        #expect(link.author == Text(verbatim: "Priya"))
        #expect(link.content == .available(
            kind: .text,
            excerpt: Text(verbatim: "This is the one I meant: https://example.com/fair/maps")
        ))
        let photo = thread.quote(of: "m3")
        #expect(photo.content == .available(kind: .photo, thumbnail: ImageReference(id: SampleChats.stallMap)))
        #expect(thread.quote(of: "m2").author == Text(verbatim: "You"))
    }
}
