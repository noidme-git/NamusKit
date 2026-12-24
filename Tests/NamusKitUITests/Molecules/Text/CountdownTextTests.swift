import Foundation
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

struct CountdownTextTests {
    static let end = Date(timeIntervalSince1970: 1_796_000_000)
    /// The warning a countdown gives by default: its last hour.
    static let hour: TimeInterval = 3_600

    @Test("A countdown runs, ends soon in its last hour, and ends when no time is left", arguments: [
        (7_200.0, CountdownPhase.running),
        (3_601, .running),
        (3_600, .endingSoon),
        (1, .endingSoon),
        (0, .ended),
        (-5, .ended)
    ])
    func phase(secondsLeft: TimeInterval, phase: CountdownPhase) {
        let now = Self.end.addingTimeInterval(-secondsLeft)
        #expect(CountdownPhase(now: now, end: Self.end, warning: Self.hour) == phase)
    }

    @Test("An app's own threshold decides when it ends soon; zero or less never warns", arguments: [
        (601.0, 600.0, CountdownPhase.running),
        (600, 600, .endingSoon),
        (30, 600, .endingSoon),
        (30, 0, .running),
        (30, -60, .running),
        (0, 600, .ended)
    ])
    func customThreshold(secondsLeft: TimeInterval, warning: TimeInterval, phase: CountdownPhase) {
        let now = Self.end.addingTimeInterval(-secondsLeft)
        #expect(CountdownPhase(now: now, end: Self.end, warning: warning) == phase)
    }

    @Test("A threshold is read in seconds, with its fraction, and never below zero, by the kit's one reading of them")
    func interval() {
        #expect(TokenSafety.seconds(.seconds(3_600)) == 3_600)
        #expect(TokenSafety.seconds(.milliseconds(1_500)) == 1.5)
        #expect(TokenSafety.seconds(.seconds(-5)) == 0, "a negative threshold never warns")
    }

    /// With a threshold off the whole minutes, the phase would change up to a minute late.
    @Test("The updates take in the moment an app's own threshold starts warning")
    func customWarningUpdate() {
        let start = Self.end.addingTimeInterval(-200)
        let schedule = CountdownSchedule(end: Self.end, step: .minute, warning: 90)
        let dates = Array(schedule.entries(from: start, mode: .normal))
        #expect(dates == [
            start, Self.end.addingTimeInterval(-180), Self.end.addingTimeInterval(-120),
            Self.end.addingTimeInterval(-90), Self.end.addingTimeInterval(-60), Self.end
        ])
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
        arguments: Theme.Family.allCases, Appearance.allCases
    )
    func contrast(family: Theme.Family, appearance: Appearance) {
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
        let schedule = CountdownSchedule(end: Self.end, step: .minute, warning: Self.hour)
        let dates = Array(schedule.entries(from: start, mode: .normal))
        #expect(dates == [start, Self.end.addingTimeInterval(-120), Self.end.addingTimeInterval(-60), Self.end])
    }

    @Test("The updates take in the start of the last hour, so the phase changes on time")
    func lastHour() {
        let start = Self.end.addingTimeInterval(-3_700)
        let schedule = CountdownSchedule(end: Self.end, step: .minute, warning: Self.hour)
        let dates = Array(schedule.entries(from: start, mode: .normal))
        #expect(dates.contains(Self.end.addingTimeInterval(-3_600)))
        #expect(dates.last == Self.end)
        #expect(dates.count == 63)
    }

    @Test("By the second, with no warning, it updates now, at each whole second back from the end, and at the end")
    func secondSteps() {
        let start = Self.end.addingTimeInterval(-2.5)
        let dates = Array(CountdownSchedule(end: Self.end, step: .second).entries(from: start, mode: .normal))
        #expect(dates == [
            start,
            start.addingTimeInterval(0.5),
            start.addingTimeInterval(1.5),
            Self.end
        ])
        let late = Array(CountdownSchedule(end: Self.end, step: .second).entries(
            from: Self.end.addingTimeInterval(1),
            mode: .normal
        ))
        #expect(late == [Self.end.addingTimeInterval(1)], "an end that has passed updates once")
    }

    @Test("Inside a view that colours it, such as a button, it takes that view's colour; alone, its phase's")
    func inheritedColour() {
        #expect(CountdownFace.look(inheritsColor: true).coloring == .inherited)
        #expect(CountdownFace.look(inheritsColor: false) == TextRole.emphasis.look)
    }

    @Test("A countdown that has ended updates once, and never again")
    func ended() {
        let start = Self.end.addingTimeInterval(10)
        let schedule = CountdownSchedule(end: Self.end, step: .minute, warning: Self.hour)
        #expect(Array(schedule.entries(from: start, mode: .normal)) == [start])
        #expect(Array(schedule.entries(from: Self.end, mode: .normal)) == [Self.end])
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
        #expect(isEnded == (CountdownPhase(now: now, end: Self.end, warning: Self.hour) == .ended))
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

    /// The last hour of a countdown was only the warning's colour.
    @Test("With the setting on, a countdown ending soon leads with an hourglass; otherwise no phase shows a symbol")
    func countdown() {
        #expect(CountdownPhase.endingSoon.symbol(differentiatesWithoutColor: true) != nil)
        for phase in CountdownPhase.allCases {
            #expect(phase.symbol(differentiatesWithoutColor: false) == nil)
            if phase != .endingSoon {
                #expect(phase.symbol(differentiatesWithoutColor: true) == nil, "\(phase)")
            }
        }
    }
}

@MainActor
struct CountdownAccessibilityTests {
    private static let end = Date(timeIntervalSinceReferenceDate: 1_000_000)

    @Test("VoiceOver calls a countdown Time left, reads the time left in words, and knows it changes often")
    func running() {
        let now = Self.end.addingTimeInterval(-(2 * 3_600 + 14 * 60 + 9))
        let accessibility = CountdownSpeech.accessibility(now: now, end: Self.end, endedText: Text(verbatim: "Ended"))
        #expect(accessibility.englishLabel == "Time left")
        #expect(accessibility.englishValue == "2 hours, 14 minutes")
        #expect(accessibility.traits == .updatesFrequently)
    }

    @Test("Once it's ended, VoiceOver reads the app's words for the end, and no longer hears it change")
    func ended() {
        let accessibility = CountdownSpeech.accessibility(
            now: Self.end.addingTimeInterval(5),
            end: Self.end,
            endedText: Text(verbatim: "Ended")
        )
        #expect(accessibility.englishLabel == "Time left")
        #expect(accessibility.value == .given(Text(verbatim: "Ended")))
        #expect(accessibility.traits == [])
    }
}
