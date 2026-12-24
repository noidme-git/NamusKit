import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// A conversation item's bubble, drawn: it offers Try Again only where its thread lets the person send it again,
/// never on a failed status alone.
@MainActor
struct ChatItemTests {
    private let now = SampleChats.moment

    /// What a drawn item asked its page to do.
    private final class Asked {
        var actions: [ChatAction] = []
    }

    /// The conversation `id`, holding only two of the person's items that failed to send: words, and an offer.
    private func thread(_ id: String) -> ChatThread {
        var chat = SampleChats.chat(id, at: now)
        chat.messages = [
            SampleMessage(id: "words", author: nil, date: now, content: .text("On my way"), status: .failed),
            SampleMessage(
                id: "offer", author: nil, date: now,
                content: .offer(SampleOfferStep(offer: "offer", .make, amount: 2_000)), status: .failed
            )
        ]
        return ChatThread(chat)
    }

    /// The item `id` of `thread`, drawn alone in its run, asking `asked` for what it does.
    private func drawn(
        _ id: String,
        in thread: ChatThread,
        asking asked: Asked = Asked()
    ) throws -> DrawnAccessibility {
        let message = try #require(thread.messages.first { $0.id == id })
        let item = ChatItem(entry: thread.entry(for: message, run: .alone)) { asked.actions.append($0) }
        return DrawnAccessibility(item)
    }

    /// Whether a drawn item offers Try Again by name, as VoiceOver's Actions rotor finds it.
    private func offersTryAgain(_ drawn: DrawnAccessibility) -> Bool {
        drawn.applied.contains { value in value.actions.contains { $0.name.spokenEnglish == "Try Again" } }
    }

    @Test("With one person, failed words offer Try Again, which sends them again; a failed offer offers none")
    func retryWithOnePerson() throws {
        let thread = thread(SampleChats.featured.id)
        let asked = Asked()
        let words = try drawn("words", in: thread, asking: asked)
        #expect(offersTryAgain(words))
        try words.performAction(named: "Try Again")
        #expect(asked.actions == [.retry("words")])

        #expect(!offersTryAgain(try drawn("offer", in: thread)), "the failed offer reached no one: it's made again")
    }

    @Test("In a group, a failed offer keeps Try Again, which goes to the members it missed")
    func retryInGroup() throws {
        #expect(offersTryAgain(try drawn("offer", in: thread("g201"))))
    }
}
