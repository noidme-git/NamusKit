import Foundation
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// A conversation's photos and videos full screen: every one, oldest first, opened at the one tapped, an album's
/// photos each its own, each known by its item and its place there, so two items may hold the same picture; who sent
/// each, named as the conversation names them; a photo seen once alone, only before it's opened, and used up as it
/// shows; Delete, which asks first and names what goes, then deletes the item in the conversation; Reply, which
/// answers the item in the conversation; the video in the app's player; what each state writes (never a name or a
/// picture's identity); and its drawing in both directions and at the largest text size.
@MainActor
struct ChatMediaPageTests {
    private let now = SampleChats.moment

    /// The featured conversation, with every kind of media in it.
    private var thread: ChatThread {
        ChatThread(.oneToOne, now: now)
    }

    /// What a log must never hold: the conversation's words and people, and the pictures' identities.
    private var hidden: [String] {
        PageChecks.chatWords
            + ["stall-map", "hall-walk", "stall-1", "stall-2", "stall-3", "stall-4", SampleChats.fairPass]
    }

    /// The full screen that opening the picture at `index` of the item `message` of the featured conversation shows.
    private func opening(_ message: String, at index: Int = 0) throws -> ChatMedia {
        var thread = thread
        let media = thread.perform(.open(message, index: index), at: now)
        return try #require(media)
    }

    /// Whether `accessibility` is a photo's or a video's thumbnail, which a tap opens.
    private static func isThumbnail(_ accessibility: ViewAccessibility) -> Bool {
        accessibility.activation == ViewAccessibility.ActionValue(MediaThumbnailLook.Action.open)
    }

    @Test("A conversation's photos and videos open oldest first, at the one tapped, an album's photos each its own")
    func items() throws {
        let media = try opening("m11", at: 2)
        #expect(media.items.map(\.id) == ["m3#0", "m10#0", "m11#0", "m11#1", "m11#2", "m11#3"])
        #expect(media.items.map(\.picture) == ["stall-map", "hall-walk", "stall-1", "stall-2", "stall-3", "stall-4"])
        #expect(media.selection == 4)
        #expect(media.items.map(\.message) == ["m3", "m10", "m11", "m11", "m11", "m11"])
        #expect(media.items[1].kind == .video(length: .seconds(32)))
        #expect(media.items.map(\.access) == [.protected, .open, .open, .open, .open, .open])
        #expect(media.items.allSatisfy { $0.sender == SampleChats.featured.title })
        #expect(media.showing?.galleryItem.image == ImageReference(id: "stall-3"))
    }

    @Test(
        "A tap on a photo, a video, an album's photo or a photo seen once opens it full screen, at the one tapped",
        arguments: [("m3", 1, "stall-map"), ("m10", 1, "hall-walk"), ("m11", 3, "stall-3"), ("m14", 1, "fair-pass")]
    )
    func tapOpens(message id: String, thumbnail: Int, picture: String) throws {
        var thread = thread
        let message = try #require(thread.messages.first { $0.id == id })
        var asked: ChatAction?
        let drawn = DrawnAccessibility(
            ChatItem(entry: thread.entry(for: message, run: .alone)) { asked = $0 }
                .frame(width: PhoneScreen.width)
        )
        var seen = 0
        try drawn.activate { accessibility in
            guard Self.isThumbnail(accessibility) else { return false }
            seen += 1
            return seen == thumbnail
        }
        let action = try #require(asked)
        let opened = thread.perform(action, at: now)
        let media = try #require(opened)
        #expect(media.showing?.message == id)
        #expect(media.showing?.picture == picture)
    }

    @Test("Two items may hold the same picture: each is known by its item and place, so the second opens and goes")
    func samePicture() throws {
        var thread = thread
        let album = SampleMessageContent.album(["pick-1", "pick-2"])
        thread.send([album, album], at: now)
        let sent = thread.messages.suffix(2).map(\.id)
        let opened = thread.perform(.open(sent[1], index: 1), at: now)
        var media = try #require(opened)
        #expect(Set(media.items.map(\.id)).count == media.items.count, "no two share an identity")
        let showing = try #require(media.showing)
        #expect(showing.message == sent[1])
        #expect(showing.index == 1)
        #expect(showing.picture == "pick-2")
        #expect(media.delete() == sent[1], "Delete deletes the item showing, not the first with its picture")
        #expect(media.items.filter { $0.picture == "pick-2" }.map(\.message) == [sent[0]])
        #expect(media.showing?.id == ChatMediaItem.id(of: sent[0], at: 1))
    }

    @Test("Who sent each is named as the conversation names them, even someone outside the person's contacts")
    func senders() throws {
        let tara = SampleContact(id: "s900", name: "Tara", about: "Sells what she made")
        var thread = ChatThread(SampleChat(subject: .person(tara), messages: [
            SampleMessage(id: "p1", author: "s900", date: now, content: .photo("pick-1")),
            SampleMessage(id: "p2", author: nil, date: now, content: .photo("pick-2"))
        ]))
        let opened = thread.perform(.open("p1", index: 0), at: now)
        let media = try #require(opened)
        #expect(media.items.map(\.sender) == ["Tara", "You"])
    }

    @Test("A photo seen once opens alone and shows before it's used up; then it opens no more, and nothing else opens")
    func viewOnce() throws {
        var thread = thread
        let opened = thread.perform(.open("m14", index: 0), at: now)
        let media = try #require(opened, "it shows before it's used up")
        #expect(media.items.map(\.id) == ["m14#0"])
        #expect(media.items.map(\.picture) == [SampleChats.fairPass])
        #expect(media.showing?.access == .viewOnce)
        let content = thread.messages.first { $0.id == "m14" }?.content
        #expect(content == .viewOncePhoto(SampleChats.fairPass, isOpened: true), "it's used up as it shows")
        #expect(thread.perform(.open("m14", index: 0), at: now) == nil, "once opened it's gone")
        #expect(thread.perform(.open("m7", index: 0), at: now) == nil, "a file opens no full screen")
        #expect(thread.perform(.open("m11", index: 4), at: now) == nil, "an album opens only at its own photos")
        #expect(thread.perform(.open("nothing", index: 0), at: now) == nil)
    }

    @Test("Delete asks first and names what goes: a photo, a video, or every photo of an album", arguments: [
        ("m3", 0, "Delete this photo?"),
        ("m10", 0, "Delete this video?"),
        ("m11", 1, "Delete all 4 photos of this album?")
    ])
    func deleteQuestion(message: String, index: Int, question: String) throws {
        #expect(try opening(message, at: index).deleteQuestion == question)
    }

    @Test("Deleting removes every photo of the item it came in and shows the next; with none left the screen closes")
    func delete() throws {
        var media = try opening("m11", at: 3)
        #expect(media.delete() == "m11")
        #expect(media.items.map(\.picture) == ["stall-map", "hall-walk"])
        #expect(media.selection == 1, "the photos after it are gone, so the last one left shows")
        #expect(!media.isEmpty)
        var once = try opening("m14")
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

    @Test("Reply goes back to the conversation to answer the item the photo showing came in")
    func reply() throws {
        var thread = thread
        let opened = thread.perform(.open("m11", index: 1), at: now)
        let media = try #require(opened)
        var asked: [ChatAction] = []
        let drawn = DrawnAccessibility(
            ChatMediaPage(media: media) { asked.append($0) }
                .frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        try drawn.activate(named: "Reply")
        #expect(asked == [.reply("m11")])
        for action in asked {
            thread.perform(action, at: now)
        }
        #expect(thread.composing == .replying("m11"))
    }

    @Test("The video opens paused in the app's player, and plays and pauses as the person asks")
    func video() {
        var media = ChatMedia(.video, now: now)
        #expect(media.showing?.picture == "hall-walk")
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
        #expect(written.first { $0.level == .notice } == Written(.notice, shown))
        PageChecks.expectNothingPrivate(in: entries, hiding: hidden)
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: ChatMediaState.allCases
    )
    func draws(state: ChatMediaState) throws {
        try PhoneScreen.expectDraws(ChatMediaPage(state: state, now: now))
    }

    @Test("At the largest text size the full screen still draws inside a phone's screen, in both directions")
    func largestText() throws {
        try PhoneScreen.expectDraws(
            ChatMediaPage(state: .video, now: now).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the page as the viewer's container, which its escape closes")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: ChatMediaPage(state: .photos, now: now)
                .frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(MediaViewerLook.accessibility))
    }
}
