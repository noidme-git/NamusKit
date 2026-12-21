import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The conversation's page as it's drawn: the Reply action VoiceOver offers on an item and what it asks for, what
/// each state writes, and its drawing in both directions and at the largest text size.
@MainActor
struct ConversationPageTests {
    private let now = SampleChats.moment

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
                .frame(width: PageChecks.width)
        )
        try drawn.performAction(named: "Reply")
        #expect(asked == .reply("m9"))
    }

    @Test("Each state is drawn under its template's phase, and nothing written carries the conversation's words",
          arguments: [
              (ConversationState.oneToOne, "appeared phase=loaded"),
              (.group, "appeared phase=loaded"),
              (.recording, "appeared phase=loaded"),
              (.readOnly, "appeared phase=loaded"),
              (.empty, "appeared phase=empty"),
              (.offline, "appeared phase=offline"),
              (.failed, "appeared phase=failed"),
              (.loading, "appeared phase=loading")
          ])
    func states(state: ConversationState, appeared: String) {
        let entries = PageChecks.entries(of: NavigationStack { ConversationPage(state: state, now: now) })
        let written = PageChecks.written(entries, in: ConversationTemplateEvents.category)
        // Opened at the unread line, the template may note that the newest is in view before it notes it appeared.
        #expect(written.first { $0.level == .notice } == LogCoverageTests.Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.chatWords)
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: ConversationState.allCases
    )
    func draws(state: ConversationState) throws {
        try PageChecks.expectDraws(ConversationPage(state: state, now: now))
    }

    @Test("At the largest text size the conversation still draws inside a phone's screen, in both directions")
    func largestText() throws {
        try PageChecks.expectDraws(
            ConversationPage(state: .group, now: now).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: ConversationPage(state: .oneToOne, now: now)
                .frame(width: PageChecks.width, height: PageChecks.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
