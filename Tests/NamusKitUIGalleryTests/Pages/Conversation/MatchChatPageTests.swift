import Foundation
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// A conversation with a match: opened on who it's with, the time the match has left and their voice prompt; the
/// icebreakers while nobody has written and the match lasts, gone at its expiry; a comment on the prompt, quoted in the
/// composer and in the item sent; the warning in a match's last hours; no expiry once anyone writes; the match's own
/// row, drawn again only when what it shows changes; the matches page opening it; what each state writes (never a
/// name, a prompt or what anyone wrote); and its drawing in both directions and at the largest text size, on the clock.
@MainActor
struct MatchChatPageTests {
    private let now = SamplePeople.moment

    /// What a log must never hold: the people's words, the prompts, the icebreakers and what the two wrote.
    private var hidden: [String] {
        let chats = MatchChatState.allCases.map { MatchChat($0, now: now) }
        return chats.flatMap(\.thread.messages).compactMap(\.content.excerpt)
            + chats.map(\.match.voicePrompt.question)
            + MatchChat.icebreakers + ["Same here! Best of three?"]
            + PageChecks.peopleWords
    }

    @Test("A new match opens on its own row with the time left, and icebreakers fill the field while nobody writes")
    func newMatch() {
        var chat = MatchChat(.newMatch, now: now)
        #expect(chat.match.id == "u103")
        #expect(chat.thread.messages.isEmpty)
        let phase = ChatScreenLook.phase(chat.thread.phase, hasIntro: true)
        #expect(phase == .loaded, "its own row shows, not an empty state")
        #expect(chat.expiry == chat.match.matchedAt.addingTimeInterval(24 * 60 * 60))
        #expect(Int(chat.match.timeLeftShare(at: now) * 100) == 91)
        #expect(!chat.match.isExpiring(at: now))
        #expect(chat.suggestions(at: now) == MatchChat.icebreakers)
        chat.choose(1, at: now)
        #expect(chat.thread.draft == MatchChat.icebreakers[1])
        #expect(chat.thread.messages.isEmpty, "an icebreaker waits in the field for the person to send it")
    }

    @Test("Replying to the voice prompt comments on it: the composer quotes it, and the item sent answers it")
    func commentOnPrompt() throws {
        var chat = MatchChat(.newMatch, now: now)
        chat.commentOnPrompt(at: now)
        #expect(chat.thread.composing == .replying(chat.promptID))
        #expect(chat.thread.quoteKind(of: chat.promptID) == .comment)
        let prompt = chat.match.voicePrompt
        #expect(chat.thread.quote(of: chat.promptID).content == .available(
            kind: .voice(prompt.length), excerpt: Text(verbatim: prompt.question)
        ))
        #expect(chat.suggestions(at: now).isEmpty, "a comment is about the prompt, so no icebreaker crowds it")
        chat.thread.draft = "Same here! Best of three?"
        chat.thread.perform(.send, at: now)
        let sent = try #require(chat.thread.messages.last)
        #expect(sent.replyTo == chat.promptID)
        #expect(chat.thread.entry(for: sent, run: .alone).quote == chat.thread.quote(of: chat.promptID))
        #expect(chat.expiry == nil, "once the person writes, the match no longer expires")
    }

    @Test("The commenting state opens with the prompt quoted and the comment in the field")
    func commenting() {
        let chat = MatchChat(.commenting, now: now)
        #expect(chat.thread.composing == .replying(chat.promptID))
        #expect(chat.thread.draft == "Same here! Best of three?")
    }

    @Test("In its last hours a new match warns, and its ring holds the little share of the day left")
    func expiring() {
        let chat = MatchChat(.expiring, now: now)
        #expect(chat.match.id == "u104")
        #expect(chat.isWaiting)
        #expect(chat.match.isExpiring(at: now))
        #expect(Int(chat.match.timeLeftShare(at: now) * 100) == 6)
        #expect(chat.suggestions(at: now) == MatchChat.icebreakers)
    }

    @Test("Icebreakers last as long as the match: offered until it expires, gone the moment it does, on its schedule")
    func icebreakersUntilExpiry() throws {
        var chat = MatchChat(.expiring, now: now)
        let expiry = try #require(chat.expiry)
        #expect(chat.suggestions(at: now) == MatchChat.icebreakers)
        #expect(chat.suggestions(at: expiry.addingTimeInterval(-1)) == MatchChat.icebreakers)
        #expect(chat.suggestions(at: expiry).isEmpty, "an expired match suggests nothing")
        chat.choose(0, at: expiry)
        #expect(chat.thread.draft.isEmpty, "nor fills the field")
        #expect(chat.match.isExpiring(at: now))
        #expect(!chat.match.isExpiring(at: chat.match.matchedAt), "the ring's tone, at another moment")
        #expect(chat.schedule.entries(from: now, mode: .normal) == [now, expiry])
        #expect(chat.schedule.entries(from: expiry, mode: .normal) == [expiry])
        let page = MatchChatPage(state: .expiring, now: now)
        let screen = try #require(PageChecks.stored(MatchChatScreen.self, in: page.body).first)
        #expect(PageChecks.stored(MomentsSchedule.self, in: screen.body) == [chat.schedule])
        #expect(MatchChat(.replied, now: now).schedule.moments.isEmpty, "a conversation never expires")
    }

    @Test("The match's own row compares by what it shows alone: typing leaves it as it is, playing the prompt doesn't")
    func introRow() throws {
        var chat = MatchChat(.newMatch, now: now)
        func row() -> MatchIntro {
            MatchIntro(entry: chat.intro, perform: { _ in }, comment: {})
        }
        let before = row()
        #expect(before.entry == MatchIntroEntry(match: chat.match, isWaiting: true, voice: ChatVoice()))
        chat.thread.draft = "Hello"
        #expect(row() == before, "what the person types leaves the row as it is")
        chat.thread.perform(.play(chat.promptID), at: now)
        #expect(row() != before, "the prompt playing draws it again")
        let page = MatchChatPage(state: .newMatch, now: now)
        let screen = try #require(PageChecks.stored(MatchChatScreen.self, in: page.body).first)
        #expect(PageChecks.stored(EquatableView<MatchIntro>.self, in: screen.body).count == 1)
    }

    @Test("Once either has written the match no longer expires and the icebreakers go; the first item comments")
    func replied() throws {
        let chat = MatchChat(.replied, now: now)
        #expect(chat.expiry == nil)
        #expect(!chat.isWaiting, "no ring counts down once anyone has written")
        #expect(chat.suggestions(at: now).isEmpty)
        let first = try #require(chat.thread.messages.first)
        #expect(first.replyTo == chat.promptID)
        #expect(first.isMine)
        #expect(chat.thread.messages.last?.isMine == false, "the match answered")
    }

    @Test("A match's expiry is a day after the match, and warns in its last three hours")
    func expiryRules() throws {
        let match = try #require(SamplePeople.matches(at: now).first { $0.id == "u103" })
        #expect(match.expiry == match.matchedAt.addingTimeInterval(SampleMatch.lifetime))
        #expect(!match.isExpiring(at: now))
        #expect(match.isExpiring(at: match.expiry.addingTimeInterval(-SampleMatch.warningBelow + 1)))
        #expect(match.timeLeftShare(at: match.expiry.addingTimeInterval(60)) == 0)
        #expect(match.timeLeftShare(at: match.matchedAt) == 1)
    }

    @Test("The matches page opens a match's own conversation, with who it's with")
    func openedFromList() throws {
        var list = MatchList(.newMatches, now: now)
        let opened = list.open("u103")
        #expect(opened)
        let chat = try #require(list[chat: "u103"])
        #expect(chat.thread.subject.id == "u103")
        #expect(chat.thread.subject.title == SamplePeople.person("u103").name)
        #expect(chat.suggestions(at: list.now) == MatchChat.icebreakers)
    }

    @Test(
        "Each state is drawn loaded, its icebreakers counted, and nothing written carries a name or anyone's words",
        arguments: MatchChatState.allCases
    )
    func states(state: MatchChatState) {
        // The page draws on the clock, so it's set up now, as a person opens it.
        let opened = Date.now
        let entries = PageChecks.entries(of: NavigationStack { MatchChatPage(state: state, now: opened) })
        let written = PageChecks.written(entries, in: ConversationTemplateEvents.category)
        #expect(written.first { $0.level == .notice } == Written(.notice, "appeared phase=loaded"))
        let chips = MatchChat(state, now: opened).suggestions(at: opened).count
        let shown = PageChecks.written(entries, in: SuggestionChipsEvents.category)
        #expect(shown.first == (chips == 0 ? nil : Written(.debug, "shown count=\(chips)")))
        PageChecks.expectNothingPrivate(in: entries, hiding: hidden)
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: MatchChatState.allCases
    )
    func draws(state: MatchChatState) throws {
        try PhoneScreen.expectDraws(MatchChatPage(state: state))
    }

    @Test("At the largest text size the match chat still draws inside a phone's screen, in both directions")
    func largestText() throws {
        try PhoneScreen.expectDraws(
            MatchChatPage(state: .expiring).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: MatchChatPage(state: .newMatch)
                .frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
