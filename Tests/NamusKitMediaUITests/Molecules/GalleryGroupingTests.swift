import Foundation
import SwiftUI
import Testing
@testable import NamusKitMediaUI

@Suite("Grouping a gallery")
struct GalleryGroupingTests {
    /// 15 June 2026, 12:00 UTC, a Monday: the tests' "now".
    let now = at(165 * day + 12 * 3600)

    /// The style a heading writes a day, month or year in, in UTC.
    func style() -> Date.FormatStyle {
        Date.FormatStyle(calendar: utc, timeZone: utc.timeZone, capitalizationContext: .standalone)
    }

    @Test("No items make no sections")
    func empty() {
        #expect(GalleryGrouping(calendar: utc).sections(of: [], now: now).isEmpty)
    }

    @Test("By month, newest first: sections and the items in each, each section from the month's start")
    func byMonth() throws {
        let june2 = makeItem("june2", date: at(152 * day + 3600))
        let june14 = makeItem("june14", date: at(164 * day))
        let may31 = makeItem("may31", date: at(150 * day + 23 * 3600))
        let jan1 = makeItem("jan1", date: testStartDate)

        let sections = GalleryGrouping(by: .month, calendar: utc).sections(of: [june2, may31, jan1, june14], now: now)

        #expect(sections.map(\.items) == [[june14, june2], [may31], [jan1]])
        #expect(sections.map(\.id) == [at(151 * day), at(120 * day), testStartDate])
        #expect(sections[0].interval == DateInterval(start: at(151 * day), end: at(181 * day)))
        #expect(sections.map(\.heading) == [
            .formatted(at(151 * day), style().month(.wide)),
            .formatted(at(120 * day), style().month(.wide)),
            .formatted(testStartDate, style().month(.wide))
        ])
    }

    @Test("Oldest first puts the sections and their items the other way round")
    func oldestFirst() {
        let first = makeItem("first", date: at(10))
        let second = makeItem("second", date: at(20))
        let later = makeItem("later", date: at(40 * day))

        let sections = GalleryGrouping(by: .month, order: .forward, calendar: utc)
            .sections(of: [later, second, first], now: now)

        #expect(sections.map(\.items) == [[first, second], [later]])
    }

    @Test("Items from the same moment keep the order they came in, whichever way the sections go")
    func ties() {
        let first = makeItem("a", date: at(100))
        let second = makeItem("b", date: at(100))
        let third = makeItem("c", date: at(100))

        for order in [SortOrder.forward, .reverse] {
            let grouping = GalleryGrouping(by: .day, order: order, calendar: utc)
            let sections = grouping.sections(of: [second, third, first], now: now)
            #expect(sections.map(\.items) == [[second, third, first]])
        }
    }

    @Test("By day: today and yesterday by name, other days this year by weekday, and other years' with their year")
    func byDay() {
        let today = makeItem("today", date: now.addingTimeInterval(-3600))
        let yesterday = makeItem("yesterday", date: now.addingTimeInterval(-day))
        let earlier = makeItem("earlier", date: at(100 * day))
        let lastYear = makeItem("last-year", date: at(-day))

        let sections = GalleryGrouping(by: .day, calendar: utc)
            .sections(of: [lastYear, earlier, yesterday, today], now: now)

        #expect(sections.map(\.heading) == [
            .today,
            .yesterday,
            .formatted(at(100 * day), style().weekday(.wide).day().month(.wide)),
            .formatted(at(-day), style().day().month(.wide).year())
        ])
    }

    @Test("A month in another year shows its year")
    func monthOfAnotherYear() {
        let december = makeItem("december", date: at(-10 * day))

        let sections = GalleryGrouping(by: .month, calendar: utc).sections(of: [december], now: now)

        #expect(sections.map(\.heading) == [.formatted(at(-31 * day), style().month(.wide).year())])
    }

    @Test("By year, each section is headed by its year")
    func byYear() {
        let thisYear = makeItem("this", date: at(10 * day))
        let lastYear = makeItem("last", date: at(-10 * day))

        let sections = GalleryGrouping(by: .year, calendar: utc).sections(of: [lastYear, thisYear], now: now)

        #expect(sections.map(\.items) == [[thisYear], [lastYear]])
        #expect(sections.map(\.heading) == [
            .formatted(testStartDate, style().year()),
            .formatted(at(-365 * day), style().year())
        ])
    }

    @Test("Days break in the calendar's time zone")
    func timeZone() throws {
        var kolkata = Calendar(identifier: .gregorian)
        kolkata.timeZone = try #require(TimeZone(identifier: "Asia/Kolkata"))
        // 20:00 UTC on 14 June is 01:30 on 15 June in Kolkata: today there, yesterday in UTC.
        let lateEvening = makeItem("late", date: now.addingTimeInterval(-16 * 3600))

        let inKolkata = GalleryGrouping(by: .day, calendar: kolkata).sections(of: [lateEvening], now: now)
        let inUTC = GalleryGrouping(by: .day, calendar: utc).sections(of: [lateEvening], now: now)

        #expect(inKolkata.map(\.heading) == [.today])
        #expect(inUTC.map(\.heading) == [.yesterday])
    }

    @Test("An item from after now is in its own day, named by its date")
    func future() {
        let tomorrow = makeItem("tomorrow", date: now.addingTimeInterval(day))
        let today = makeItem("today", date: now)

        let sections = GalleryGrouping(by: .day, calendar: utc).sections(of: [today, tomorrow], now: now)

        #expect(sections.map(\.items) == [[tomorrow], [today]])
        #expect(sections.map(\.heading) == [
            .formatted(at(166 * day), style().weekday(.wide).day().month(.wide)),
            .today
        ])
    }

    @Test("A section made for a preview keeps its interval, items and the app's title")
    func previewSection() {
        let interval = DateInterval(start: now, duration: day)
        let items = [makeItem("a", date: now), makeItem("b", date: now)]
        let section = GallerySection(interval: interval, items: items, title: Text(verbatim: "Holiday"))
        #expect(section.id == now)
        #expect(section.interval == interval)
        #expect(section.items == items)
        #expect(section.heading == .title(Text(verbatim: "Holiday")))
        #expect(section.heading != .title(Text(verbatim: "Work")))
    }
}
