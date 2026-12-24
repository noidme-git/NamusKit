import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension AccessibilityCoverageTests {
    /// The structure alone passed a component that read another state's words, or renamed its actions: so each drawn
    /// sample's words are compared too, resolved in English, except where they're worked out from the moment the
    /// sample is drawn.
    @Test("Every sample, as drawn, says its reading's words: its label, value, hint, actions and Voice Control names")
    func everySampleSaysItsWords() {
        for sample in ComponentSample.allCases where !Self.wordsDependOnTheMoment.contains(sample) {
            let applied = AppliedAccessibilityReading.values(in: Self.drawn(sample)).map { accessibility in
                (structure: AccessibilityStructure(accessibility), words: AccessibilityWords(accessibility))
            }
            for expected in Self.reading(of: sample).applied {
                let structure = AccessibilityStructure(expected)
                let words = AccessibilityWords(expected)
                let says = applied.contains { $0.structure == structure && $0.words == words }
                #expect(says, "\(sample) doesn't say \(words); it says \(applied.map(\.words))")
            }
        }
    }

    /// The samples whose words are worked out from the moment they're drawn, such as "2 hours left" or "today": their
    /// structure is compared, and their words in their components' own tests, on an injected moment.
    static let wordsDependOnTheMoment: Set<ComponentSample> = [
        .text(.countdown), .text(.countdownEndingSoon), .text(.countdownEnded),
        .text(.countdownMinutes), .text(.countdownDays),
        .text(.timestampRelative), .text(.timestampDate), .text(.timestampTime),
        .content(.deliveryPromiseLine), .content(.deliveryPromiseLineCompact),
        .conversation(.timestampCompact), .conversation(.timestampDay), .conversation(.timestampLastSeen),
        .progress(.countdown), .progress(.countdownEndingSoon), .progress(.countdownEnded),
        .form(.cooldownButtonCooling),
        .share(.locationCardLive), .share(.locationCardCourier),
        .display(.quotaMeterRenewsOn)
    ]

    /// What VoiceOver gets from a countdown the gallery draws in minutes, 200 of them, or in days, five of them.
    static func styledCountdown(_ sample: TextSample) -> Reading {
        let isDays = sample == .countdownDays
        return .element(CountdownSpeech.accessibility(
            isDays ? .days : .minutes,
            now: moment,
            end: moment.addingTimeInterval(isDays ? 5 * 24 * 60 * 60 : 200 * 60),
            endedText: Text(verbatim: "Ended"),
            calendar: TimestampFormat.zoned(calendar, in: utc)
        ))
    }

    /// `sample` as the gallery draws it, read in English in India, on the Gregorian calendar, in UTC: the locale,
    /// calendar and zone the readings are worked out in.
    static func drawn(_ sample: ComponentSample) -> some View {
        ComponentSampleView(sample: sample)
            .environment(\.locale, Locale(identifier: "en_IN"))
            .environment(\.calendar, calendar)
            .environment(\.timeZone, utc)
    }
}
