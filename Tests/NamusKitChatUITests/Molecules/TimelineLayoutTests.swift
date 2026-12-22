import NamusKitUI
import Testing
@testable import NamusKitChatUI

/// The timeline starts each day, places the unread line, joins runs, names a group's authors and resolves quotes.
struct TimelineLayoutTests {
    func layout(isGroup: Bool = false, runPolicy: RunPolicy = RunPolicy()) -> TimelineLayout {
        TimelineLayout(runPolicy: runPolicy, calendar: utc, isGroup: isGroup, people: TestPeople(), media: nil)
    }

    func items(
        _ messages: [MessageRecord],
        isGroup: Bool = false,
        divider: UnreadDivider? = nil,
        quoted: [MessageRecord] = [],
        pending: Set<MessageRecord.ID> = []
    ) -> [TimelineItem] {
        var known: [MessageRecord.ID: MessageRecord] = [:]
        for message in quoted + messages {
            known[message.key.id] = message
        }
        return layout(isGroup: isGroup).items(
            for: messages,
            unreadDivider: divider,
            quoted: known,
            pendingQuotes: pending
        )
    }

    @Test("No messages make an empty timeline")
    func empty() {
        #expect(items([]).isEmpty)
    }

    @Test("Each day starts before its first message")
    func days() {
        let day = 86_400.0
        let timeline = items([
            incoming("One", id: "1", at: 60),
            incoming("Two", id: "2", at: 120),
            incoming("Three", id: "3", at: day + 60)
        ])
        #expect(timeline.map(\.id) == [
            .day(at(0)), .message(key("1")), .message(key("2")), .day(at(day)), .message(key("3"))
        ])
    }

    @Test("A day starts by the messages' place in history, and a bubble still shows its author's time")
    func daysByHistory() {
        let day = 86_400.0
        let timeline = items([
            incoming("One", id: "1", at: day + 60),
            // Its author's clock ran a day behind: it came after "One", on the same day of history.
            outgoing("Two", id: "2", at: 120, inHistoryAt: day + 120)
        ])
        #expect(timeline.map(\.id) == [.day(at(day)), .message(key("1")), .message(key("2", from: you))])
        #expect(timeline.messageItems.map(\.date) == [at(day + 60), at(120)])
    }

    @Test("One author's messages run together, and another author's start a new run")
    func runs() {
        let timeline = items([
            incoming("1", id: "1", at: 1),
            incoming("2", id: "2", at: 2),
            incoming("3", id: "3", at: 3),
            outgoing("4", id: "4", at: 4),
            incoming("5", id: "5", at: 5)
        ])
        #expect(timeline.messageItems.map(\.run) == [.first, .middle, .last, .alone, .alone])
    }

    @Test("A new day breaks a run")
    func dayBreaksRun() {
        let timeline = items([incoming("Late", id: "1", at: 86_399), incoming("Early", id: "2", at: 86_401)])
        #expect(timeline.messageItems.map(\.run) == [.alone, .alone])
    }

    @Test("The unread line goes above the first unread message and breaks its run")
    func unreadLine() throws {
        let messages = [
            incoming("Read", id: "1", at: 1, isRead: true),
            incoming("New", id: "2", at: 2),
            incoming("Newer", id: "3", at: 3)
        ]
        let divider = try #require(UnreadDivider(in: messages, unreadCount: 2))
        let timeline = items(messages, divider: divider)
        #expect(timeline.map(\.id) == [
            .day(at(0)), .message(key("1")), .unreadDivider, .message(key("2")), .message(key("3"))
        ])
        #expect(timeline.contains(.unreadDivider(count: 2)))
        #expect(timeline.messageItems.map(\.run) == [.alone, .first, .last])
    }

    @Test("In a group, a message from someone else names its author at the start of its run")
    func groupAuthors() {
        let timeline = items(
            [
                incoming("1", id: "1", from: asha, in: team.id, at: 1),
                incoming("2", id: "2", from: asha, in: team.id, at: 2),
                incoming("3", id: "3", from: ravi, in: team.id, at: 3),
                outgoing("4", id: "4", in: team, at: 4)
            ],
            isGroup: true
        )
        #expect(timeline.messageItems.map(\.author?.name) == ["asha", nil, "ravi", nil])
    }

    @Test("A conversation with one person names no one")
    func directNamesNoOne() {
        let timeline = items([incoming("1", id: "1", at: 1), incoming("2", id: "2", at: 2)])
        #expect(timeline.messageItems.allSatisfy { $0.author == nil })
    }

    @Test("A reply quotes a message shown, or one looked up beyond them")
    func quotesKnown() {
        let shown = incoming("Shown", id: "shown", at: 1)
        let older = incoming("Older", id: "older", at: -500)
        let timeline = items(
            [
                shown,
                outgoing("Re shown", id: "r1", at: 2, inReplyTo: id("shown")),
                outgoing("Re older", id: "r2", at: 3, inReplyTo: id("older"))
            ],
            quoted: [older]
        )
        let people = TestPeople()
        #expect(timeline.messageItems[1].quote == QuoteSummary(shown, author: people.author(shown.key.author)))
        #expect(timeline.messageItems[2].quote == QuoteSummary(older, author: people.author(older.key.author)))
        #expect(timeline.messageItems.map(\.inReplyTo) == [nil, shown.key, older.key])
    }

    @Test("A reply shows no quote while its original is looked up, and an unavailable one once it isn't found")
    func quotesPendingAndMissing() {
        let reply = outgoing("Re", id: "r", at: 1, inReplyTo: id("gone"))
        #expect(items([reply], pending: [id("gone")]).messageItems.first?.quote == nil)
        #expect(items([reply]).messageItems.first?.quote?.content == .unavailable)
    }

    @Test("A reply can't quote a message from another conversation")
    func quotesStayInTheirConversation() {
        let elsewhere = incoming("Secret elsewhere", id: "x", in: team.id, at: 1)
        let reply = incoming("Re", id: "r", at: 2, inReplyTo: id("x"))
        #expect(items([reply], quoted: [elsewhere]).messageItems.first?.quote?.content == .unavailable)
    }

    @Test("A message that isn't a reply has no quote")
    func noReplyNoQuote() {
        #expect(items([incoming("Hi")]).messageItems.first?.quote == nil)
    }
}
