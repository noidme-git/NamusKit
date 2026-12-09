import Foundation
import Testing
@testable import NamusKitUI

struct CountdownTextTests {
    static let end = Date(timeIntervalSince1970: 1_796_000_000)

    @Test("A countdown runs, ends soon in its last hour, and ends when no time is left", arguments: [
        (7_200.0, CountdownPhase.running),
        (3_601, .running),
        (3_600, .endingSoon),
        (1, .endingSoon),
        (0, .ended),
        (-5, .ended)
    ])
    func phase(secondsLeft: TimeInterval, phase: CountdownPhase) {
        #expect(CountdownPhase(now: Self.end.addingTimeInterval(-secondsLeft), end: Self.end) == phase)
    }

    @Test("Ending soon takes the warning's text colour; running and ended read as text too")
    func colours() {
        let palette = Theme.glass.palette(for: .light)
        #expect(CountdownPhase.running.color(in: palette) == palette.primaryText)
        #expect(CountdownPhase.endingSoon.color(in: palette) == palette.warning.text)
        #expect(CountdownPhase.ended.color(in: palette) == palette.secondaryText)
    }

    @Test(
        "Every phase's colour reads as text in every theme and appearance",
        arguments: ThemeFamily.allCases, Appearance.allCases
    )
    func contrast(family: ThemeFamily, appearance: Appearance) {
        let check = ContrastCases.Case(palette: family.theme.palette(for: appearance), appearance: appearance, name: "")
        for phase in CountdownPhase.allCases {
            for surface in check.surfaces {
                let ratio = phase.color(in: check.palette).contrastRatio(with: surface)
                #expect(check.text.isMet(by: ratio), "\(phase)")
            }
        }
    }

    @Test("The view updates now, at each whole minute counted back from the end, and at the end, then stops")
    func schedule() {
        let start = Self.end.addingTimeInterval(-150)
        let dates = Array(CountdownSchedule(end: Self.end).entries(from: start, mode: .normal))
        #expect(dates == [start, Self.end.addingTimeInterval(-120), Self.end.addingTimeInterval(-60), Self.end])
    }

    @Test("The updates take in the start of the last hour, so the phase changes on time")
    func lastHour() {
        let start = Self.end.addingTimeInterval(-3_700)
        let dates = Array(CountdownSchedule(end: Self.end).entries(from: start, mode: .normal))
        #expect(dates.contains(Self.end.addingTimeInterval(-3_600)))
        #expect(dates.last == Self.end)
        #expect(dates.count == 63)
    }

    @Test("A countdown that has ended updates once, and never again")
    func ended() {
        let start = Self.end.addingTimeInterval(10)
        #expect(Array(CountdownSchedule(end: Self.end).entries(from: start, mode: .normal)) == [start])
        #expect(Array(CountdownSchedule(end: Self.end).entries(from: Self.end, mode: .normal)) == [Self.end])
    }

    /// The value changes while the label, "Time left", stays: a view around the countdown can label it in its own
    /// words, such as "Sale ends in", and VoiceOver still reads the time left.
    @Test("VoiceOver's value is the time left rounded down to the minute, under a minute, or ended", arguments: [
        (8_130.0, CountdownSpeech.Value.timeLeft(.seconds(8_100))),
        (60, .timeLeft(.seconds(60))),
        (119, .timeLeft(.seconds(60))),
        (59, .underAMinute),
        (1, .underAMinute),
        (0, .ended),
        (-30, .ended)
    ])
    func spokenValue(secondsLeft: TimeInterval, value: CountdownSpeech.Value) {
        #expect(CountdownSpeech.value(now: Self.end.addingTimeInterval(-secondsLeft), end: Self.end) == value)
    }

    @Test("VoiceOver's value says the countdown ended exactly when its phase does", arguments: [
        3_601.0, 3_600, 61, 59, 1, 0, -1
    ])
    func valueFollowsPhase(secondsLeft: TimeInterval) {
        let now = Self.end.addingTimeInterval(-secondsLeft)
        let isEnded = CountdownSpeech.value(now: now, end: Self.end) == .ended
        #expect(isEnded == (CountdownPhase(now: now, end: Self.end) == .ended))
    }

    @Test("VoiceOver hears the time left in words, in at most two units", arguments: [
        (8_100, "2 hours, 15 minutes"),
        (60, "1 minute"),
        (3 * 86_400 + 3_600 + 60, "3 days, 1 hour")
    ])
    func spokenWords(seconds: Int64, words: String) {
        let style = CountdownSpeech.style.locale(Locale(identifier: "en_US"))
        #expect(Duration.seconds(seconds).formatted(style) == words)
    }
}
