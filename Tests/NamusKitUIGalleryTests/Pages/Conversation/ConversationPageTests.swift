import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// The conversation's page as it's drawn: the Reply action VoiceOver offers on an item and what it asks for, what
/// each state writes, and its drawing in both directions and at the largest text size.
@MainActor
struct ConversationPageTests {
    private let now = SampleChats.moment
    /// When a drawing opens the page: now, as the gallery opens it. The kit's timers count on the real clock, so a
    /// recording begun at the samples' moment drew how long since that moment it had run, hundreds of hours by now,
    /// too wide for the recording bar at the largest text size.
    private let drawnNow = Date.now

    private func message(_ id: String, in thread: ChatThread) throws -> SampleMessage {
        try #require(thread.messages.first { $0.id == id })
    }

    @Test("An item's bubble offers Reply to VoiceOver, as its swipe does, and Reply quotes it in the composer")
    func replyAction() throws {
        let thread = ChatThread(.oneToOne, now: now)
        let item = try message("m9", in: thread)
        var asked: ChatAction?
        let drawn = DrawnAccessibility(
            ChatItem(entry: thread.entry(for: item, run: .first)) { asked = $0 }
                .frame(width: PhoneScreen.width)
        )
        try drawn.performAction(named: "Reply")
        #expect(asked == .reply("m9"))
    }

    @Test(
        "Each state is drawn under its template's phase, and nothing written carries the conversation's words",
        arguments: ConversationState.allCases
    )
    func states(state: ConversationState) {
        let entries = PageChecks.entries(of: NavigationStack { ConversationPage(state: state, now: now) })
        let written = PageChecks.written(entries, in: ConversationTemplateEvents.category)
        // Opened at the unread line, the template may note that the newest is in view before it notes it appeared.
        #expect(written.first { $0.level == .notice }
            == Written(.notice, "appeared phase=\(Self.phase(of: state))"))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.chatWords)
    }

    /// The phase each state's template appears in, as the log names it.
    private static func phase(of state: ConversationState) -> String {
        switch state {
        case .oneToOne, .group, .unread, .typing, .replying, .editing, .recording, .selecting, .readOnly, .stranger:
            "loaded"
        case .empty: "empty"
        case .offline: "offline"
        case .failed: "failed"
        case .loading: "loading"
        }
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: ConversationState.allCases
    )
    func draws(state: ConversationState) throws {
        try PhoneScreen.expectDraws(ConversationPage(state: state, now: drawnNow))
    }

    @Test("At the largest text size the conversation still draws inside a phone's screen, in both directions")
    func largestText() throws {
        try PhoneScreen.expectDraws(
            ConversationPage(state: .group, now: drawnNow).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: ConversationPage(state: .oneToOne, now: now)
                .frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
