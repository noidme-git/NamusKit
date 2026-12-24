import Foundation
import NamusKitUITesting
import Testing
@testable import NamusKitUI

/// A length of time and a running one: what shows, what VoiceOver reads, and when the view updates.
struct DurationTextTests {
    /// Monday, 30 November 2026, 00:53:20 UTC: the injected clock.
    static let now = Date(timeIntervalSince1970: 1_796_000_000)
    static let india = Locale(identifier: "en_IN")

    @Test("A length shows minutes and seconds, with hours from an hour, rounded down", arguments: [
        (Duration.seconds(42), "0:42"), (.seconds(0), "0:00"), (.milliseconds(59_900), "0:59"),
        (.seconds(272), "4:32"), (.seconds(3_660), "1:01:00"), (.seconds(-5), "0:00")
    ] as [(Duration, String)])
    func shown(duration: Duration, text: String) {
        let elapsed = DurationContent.length(duration).elapsed(at: Self.now)
        #expect(elapsed.formatted(DurationFormat.shownStyle(elapsed).locale(Self.india)) == text)
    }

    @Test("A running time is the whole seconds since its start, stops where it's paused, and is never negative")
    func elapsed() {
        let start = Self.now.addingTimeInterval(-272.6)
        #expect(DurationContent.running(since: start, pausedAt: nil).elapsed(at: Self.now) == .seconds(272))
        let paused = DurationContent.running(since: start, pausedAt: start.addingTimeInterval(90))
        #expect(paused.elapsed(at: Self.now) == .seconds(90))
        let ahead = DurationContent.running(since: Self.now.addingTimeInterval(3), pausedAt: nil)
        #expect(ahead.elapsed(at: Self.now) == .zero)
    }

    @Test("VoiceOver reads the time in words, and a counting time as one that updates often")
    func reading() {
        let start = Self.now.addingTimeInterval(-272)
        let counting = DurationFormat.accessibility(.running(since: start, pausedAt: nil), now: Self.now)
        #expect(counting.englishLabel == "4 minutes, 32 seconds")
        #expect(counting.traits == .updatesFrequently)
        let paused = DurationFormat.accessibility(.running(since: start, pausedAt: Self.now), now: Self.now)
        #expect(paused.englishLabel == "4 minutes, 32 seconds")
        #expect(paused.traits == [])
        let length = DurationFormat.accessibility(.length(.seconds(3_605)), now: Self.now)
        #expect(length.englishLabel == "1 hour, 5 seconds")
        #expect(length.traits == [] && length.value == nil && !length.isHidden)
    }

    /// When a view showing `content` updates from ``now``.
    static func updates(_ content: DurationContent, readsEachSecond: Bool) -> DurationSchedule.Entries {
        DurationSchedule(content, readsEachSecond: readsEachSecond).entries(from: now, mode: .normal)
    }

    @Test("Only a counting time updates, each second, and only while VoiceOver runs; the system counts the digits")
    func schedule() {
        let counting = DurationContent.running(since: Self.now, pausedAt: nil)
        let each = Array(Self.updates(counting, readsEachSecond: true).prefix(3))
        #expect(each == [Self.now, Self.now.addingTimeInterval(1), Self.now.addingTimeInterval(2)])
        #expect(Array(Self.updates(counting, readsEachSecond: false)) == [Self.now])
        let paused = DurationContent.running(since: Self.now, pausedAt: Self.now)
        #expect(Array(Self.updates(paused, readsEachSecond: true)) == [Self.now])
        let length = DurationContent.length(.seconds(9))
        #expect(Array(Self.updates(length, readsEachSecond: true)) == [Self.now])
        #expect(counting.isCounting && !paused.isCounting && !length.isCounting)
    }

    /// A start ahead of the clock had the system count from the first drawing while VoiceOver read none, so the
    /// time shown and the time read differed by the clock's skew for the rest of the call.
    @Test("A time that starts later shows and reads 0:00 until its start, then both count from its start")
    func startsLater() {
        let start = Self.now.addingTimeInterval(3)
        let content = DurationContent.running(since: start, pausedAt: nil)
        #expect(DurationFormat.shown(content, now: Self.now) == .fixed(.zero))
        #expect(DurationFormat.shown(content, now: start) == .counting(from: start))
        for offset in -2...8 {
            let moment = Self.now.addingTimeInterval(Double(offset) + 0.5)
            let read = DurationFormat.accessibility(content, now: moment).label.words
            switch DurationFormat.shown(content, now: moment) {
            case .fixed(let shown):
                #expect(read == .formatted(shown, format: DurationFormat.spokenStyle), "at \(offset)")
            case .counting(let from):
                let counted = Duration.seconds(moment.timeIntervalSince(from).rounded(.down))
                #expect(read == .formatted(counted, format: DurationFormat.spokenStyle), "at \(offset)")
            }
        }
        // The view updates at the start, so the system counts from there.
        #expect(Array(Self.updates(content, readsEachSecond: false)) == [Self.now, start])
        let each = Array(Self.updates(content, readsEachSecond: true).prefix(5))
        #expect(each == (0...4).map { Self.now.addingTimeInterval(Double($0)) })
        let between = DurationContent.running(since: Self.now.addingTimeInterval(1.5), pausedAt: nil)
        let steps = Array(Self.updates(between, readsEachSecond: true).prefix(4))
        #expect(steps == [0, 1, 1.5, 2].map { Self.now.addingTimeInterval($0) })
    }

    @Test("A paused time and a length show the fixed length VoiceOver reads; a started time, the system's count")
    func shownMatchesRead() {
        let start = Self.now.addingTimeInterval(-272)
        #expect(DurationFormat.shown(.running(since: start, pausedAt: nil), now: Self.now) == .counting(from: start))
        let paused = DurationContent.running(since: start, pausedAt: start.addingTimeInterval(90))
        #expect(DurationFormat.shown(paused, now: Self.now) == .fixed(.seconds(90)))
        #expect(DurationFormat.shown(.length(.seconds(42)), now: Self.now) == .fixed(.seconds(42)))
    }
}
