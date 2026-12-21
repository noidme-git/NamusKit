import Foundation
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A conversation's photos and videos full screen: every one, oldest first, opened at the one tapped, an album's
/// photos each its own; a photo seen once alone, and only before it's opened; Delete, which asks first and names what
/// goes, then deletes the item in the conversation; Reply, which answers the item; the video in the app's player;
/// what each state writes (never a name or a picture's identity); and its drawing in both directions and at the
/// largest text size.
@MainActor
struct ChatMediaPageTests {
    private let now = SampleChats.moment

    /// The featured conversation's items, with every kind of media in it.
    private var messages: [SampleMessage] {
        SampleChats.Messages(now: now).featured(upTo: "m17")
    }

    /// What a log must never hold: the conversation's words and people, and the pictures' identities.
    private var hidden: [String] {
        PageChecks.chatWords + ["stall-map", "hall-walk", "stall-1", "stall-2", "stall-3", "stall-4"]
    }

    @Test("A conversation's photos and videos open oldest first, at the one tapped, an album's photos each its own")
    func items() throws {
        let media = try #require(ChatMedia(messages: messages, opening: "stall-3"))
        #expect(media.items.map(\.id) == ["stall-map", "hall-walk", "stall-1", "stall-2", "stall-3", "stall-4"])
        #expect(media.selection == 4)
        #expect(media.items.map(\.message) == ["m3", "m10", "m11", "m11", "m11", "m11"])
        #expect(media.items[1].kind == .video(length: .seconds(32)))
        #expect(media.items.map(\.access) == [.protected, .open, .open, .open, .open, .open])
        #expect(media.items.allSatisfy { $0.author == "c101" })
    }

    @Test("A photo seen once shows alone, and only before it's opened; anything else opens no full screen")
    func viewOnce() throws {
        let media = try #require(ChatMedia(messages: messages, opening: "m14"))
        #expect(media.items.map(\.id) == ["m14"])
        #expect(media.items.first?.access == .viewOnce)
        var thread = ChatThread(.oneToOne, now: now)
        thread.perform(.openViewOnce("m14"), at: now)
        #expect(ChatMedia(messages: thread.messages, opening: "m14") == nil, "once opened it's gone")
        #expect(ChatMedia(messages: messages, opening: "m7") == nil, "a file opens no full screen")
        #expect(ChatMedia(messages: messages, opening: "nothing") == nil)
    }

    @Test("Delete asks first and names what goes: a photo, a video, or every photo of an album", arguments: [
        ("stall-map", "Delete this photo?"),
        ("hall-walk", "Delete this video?"),
        ("stall-2", "Delete all 4 photos of this album?")
    ])
    func deleteQuestion(id: String, question: String) throws {
        let media = try #require(ChatMedia(messages: messages, opening: id))
        #expect(media.deleteQuestion == question)
    }

    @Test("Deleting removes every photo of the item it came in and shows the next; with none left the screen closes")
    func delete() throws {
        var media = try #require(ChatMedia(messages: messages, opening: "stall-4"))
        #expect(media.delete() == "m11")
        #expect(media.items.map(\.id) == ["stall-map", "hall-walk"])
        #expect(media.selection == 1, "the photos after it are gone, so the last one left shows")
        #expect(!media.isEmpty)
        var once = try #require(ChatMedia(messages: messages, opening: "m14"))
        #expect(once.delete() == "m14")
        #expect(once.isEmpty)
    }

    @Test("Deleting from the full screen deletes the item in the conversation; a quote of it then says it's gone")
    func deleteInConversation() {
        var thread = ChatThread(.oneToOne, now: now)
        thread.perform(.delete("m11"), at: now)
        #expect(!thread.messages.contains { $0.id == "m11" })
        #expect(thread.quote(of: "m11").content == .unavailable)
        #expect(!thread.isSelecting)
    }

    @Test("Reply answers the item the photo showing came in")
    func reply() throws {
        let media = try #require(ChatMedia(messages: messages, opening: "stall-2"))
        #expect(media.showing?.message == "m11")
    }

    @Test("The video opens paused in the app's player, and plays and pauses as the person asks")
    func video() {
        var media = ChatMedia(.video, now: now)
        #expect(media.showing?.id == "hall-walk")
        #expect(media.playback == .paused)
        media.play()
        #expect(media.playback == .playing)
        media.pause()
        #expect(media.playback == .paused)
    }

    @Test("Each state shows its item among the others, and nothing written carries a name or a picture", arguments: [
        (ChatMediaState.photos, "shown index=3 count=6"),
        (.video, "shown index=1 count=6"),
        (.protected, "shown index=0 count=6"),
        (.viewOnce, "shown index=0 count=1")
    ])
    func states(state: ChatMediaState, shown: String) {
        let entries = PageChecks.entries(of: NavigationStack { ChatMediaPage(state: state, now: now) })
        let written = PageChecks.written(entries, in: MediaViewerEvents.category)
        #expect(written.first { $0.level == .notice } == LogCoverageTests.Written(.notice, shown))
        PageChecks.expectNothingPrivate(in: entries, hiding: hidden)
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: ChatMediaState.allCases
    )
    func draws(state: ChatMediaState) throws {
        try PageChecks.expectDraws(ChatMediaPage(state: state, now: now))
    }

    @Test("At the largest text size the full screen still draws inside a phone's screen, in both directions")
    func largestText() throws {
        try PageChecks.expectDraws(
            ChatMediaPage(state: .video, now: now).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the page as the viewer's container, which its escape closes")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: ChatMediaPage(state: .photos, now: now)
                .frame(width: PageChecks.width, height: PageChecks.height)
        )
        #expect(applied.contains(MediaViewerLook.accessibility))
    }
}
