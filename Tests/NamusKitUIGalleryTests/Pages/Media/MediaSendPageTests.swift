import Foundation
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// Sending photos and videos the person picked: one photo as a photo and an album's photos together, with the caption
/// after them; view once for one photo alone, the photo with it; each pick's own pictures; removing a photo while
/// another stays; a protected conversation's send, with no options; what each state writes (never the caption, a
/// picture or who it goes to); and its drawing in both directions and at the largest text size.
@MainActor
struct MediaSendPageTests {
    /// What a log must never hold: the caption, the pictures' identities and the conversation's people and groups.
    private var hidden: [String] {
        ["At the fair", "pick-1", "pick-2", "pick-3", "pick-4"] + PageChecks.chatWords
    }

    @Test("One photo goes as a photo, and a caption goes after it in its own words")
    func onePhoto() {
        var send = MediaSend(.onePhoto)
        #expect(send.items.map(\.id) == ["pick-1"])
        #expect(send.contents == [.photo("pick-1")])
        send.caption = "  At the fair "
        #expect(send.contents == [.photo("pick-1"), .text("At the fair")])
    }

    @Test("An album's photos go together as one album, a video on its own after them, then the caption typed")
    func album() {
        let send = MediaSend(.album)
        #expect(send.items.map(\.id) == ["pick-1", "pick-2", "pick-3", "pick-4"])
        #expect(send.caption == "At the fair")
        #expect(send.contents == [
            .album(["pick-1", "pick-2", "pick-4"]),
            .video("pick-3", length: .seconds(18), transfer: .complete),
            .text("At the fair")
        ])
    }

    @Test("View once is for one photo alone: it's offered with one, and sends it to be seen once")
    func viewOnce() {
        let send = MediaSend(.viewOnce)
        #expect(send.canViewOnce)
        #expect(send.isViewOnce)
        #expect(send.contents == [.viewOncePhoto("pick-1", isOpened: false)], "the photo picked goes, to be seen once")
        var album = MediaSend(.album)
        #expect(!album.canViewOnce)
        album.isViewOnce = true
        #expect(!album.contents.contains { if case .viewOncePhoto = $0 { true } else { false } },
                "with more than one, nothing goes to be seen once")
    }

    @Test("Removing the photo showing shows the next one, or the last; the last one left stays to be sent")
    func remove() {
        var send = MediaSend(.album)
        send.current = 3
        send.remove(at: 3)
        #expect(send.items.map(\.id) == ["pick-1", "pick-2", "pick-3"])
        #expect(send.current == 2)
        send.remove(at: 0)
        #expect(send.items.map(\.id) == ["pick-2", "pick-3"])
        #expect(send.current == 1, "the one showing stays showing")
        send.remove(at: 1)
        #expect(send.canViewOnce, "down to one, view once is offered again")
        #expect(!send.canRemove, "the strip and Remove go with the last one")
        send.remove(at: 0)
        #expect(send.items.map(\.id) == ["pick-2"], "the last one stays; Cancel leaves without it")
        #expect(send.contents.first == .photo("pick-2"))
        #expect(!MediaSend(.onePhoto).canRemove)
    }

    @Test("Each pick hands over pictures no earlier pick held, the third of each a video")
    func picks() {
        #expect(MediaSend.picked(2).map(\.id) == ["pick-1", "pick-2"])
        #expect(MediaSend.picked(3, after: 2).map(\.id) == ["pick-3", "pick-4", "pick-5"])
        #expect(MediaSend.picked(3, after: 2).map(\.kind) == [.photo, .photo, .video(length: .seconds(18))])
    }

    @Test("Each option has its place: View Once first while it's offered, then HD")
    func options() {
        #expect(MediaSend(.onePhoto).options == [.viewOnce, .highQuality])
        #expect(MediaSend(.album).options == [.highQuality])
        #expect(MediaSend(.protected).options.isEmpty, "a protected conversation's send has no options")
    }

    @Test("A protected conversation's send goes as it is, to the group named under the caption")
    func protected() {
        let send = MediaSend(.protected)
        #expect(send.isProtected)
        #expect(send.recipient.title == "Weekend trek")
        #expect(send.contents == [.album(["pick-1", "pick-2"])])
    }

    @Test("Each state is drawn loaded, and nothing written carries the caption, a picture or who it goes to",
          arguments: MediaSendState.allCases)
    func states(state: MediaSendState) {
        let entries = PageChecks.entries(of: NavigationStack { MediaSendPage(state: state) })
        let written = PageChecks.written(entries, in: MediaSendTemplateEvents.category)
        #expect(written.first { $0.level == .notice } == Written(.notice, "appeared phase=loaded"))
        PageChecks.expectNothingPrivate(in: entries, hiding: hidden)
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: MediaSendState.allCases
    )
    func draws(state: MediaSendState) throws {
        try PhoneScreen.expectDraws(MediaSendPage(state: state))
    }

    @Test("At the largest text size the send screen still draws inside a phone's screen, in both directions")
    func largestText() throws {
        try PhoneScreen.expectDraws(MediaSendPage(state: .album).environment(\.dynamicTypeSize, .accessibility5))
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: MediaSendPage(state: .album).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
