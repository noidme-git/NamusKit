import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension LogCoverageTests {
    /// What one of the samples of text, prices and counts writes, as ``duty(of:)`` asks; the gallery draws these
    /// samples with `TextSampleView`.
    static func textDuty(of sample: TextSample) -> Duty { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .textRoles:
            .silent(.textRole)
        case .textTones:
            .silent(.textTone)
        case .icon, .iconNamed, .iconOverMedia:
            .silent(.icon)
        case .separator, .separatorInset:
            .silent(.separator)
        case .priceText, .priceTextProminent, .priceTextFree, .priceTextUnitPrice, .priceTextRange,
             .priceTextPerPeriod, .priceTextRangePerPeriod:
            .silent(.priceText)
        case .originalPriceText, .originalPriceTextCaption:
            .silent(.originalPriceText)
        case .countText, .countTextCompact, .countTextNoun, .countTextAtLeast:
            .silent(.countText)
        case .countdown, .countdownEndingSoon, .countdownEnded:
            .writes(.countdown)
        case .countdownMinutes, .countdownDays:
            .writes(.countdown)
        case .timestampRelative, .timestampDate, .timestampTime:
            .silent(.timestampText)
        case .arrivalText:
            .silent(.arrivalText)
        case .stockInStock, .stockLimited, .stockOutOfStock, .stockUnavailableHere, .stockComingSoon, .stockPreOrder:
            .silent(.stockStatusText)
        case .matchHighlight:
            .silent(.matchHighlightText)
        }
    }

    /// Draws a ``CountdownText`` in each of its phases, and returns what it writes.
    static func driveCountdown(_ log: Log) -> [Written] {
        func countdown(until end: Date) -> some View {
            CountdownText(until: end, endedText: Text(verbatim: appText)).log(log)
        }
        // Hours either side of each phase's edge, so the clock that passes while the test draws never moves one.
        let now = Date.now
        let stage = Stage(countdown(until: now.addingTimeInterval(3 * 60 * 60)))
        stage.show(countdown(until: now.addingTimeInterval(30 * 60)))
        stage.show(countdown(until: now.addingTimeInterval(-60 * 60)))
        return [
            Written(.debug, "appeared phase=running"),
            Written(.debug, "phaseChanged phase=endingSoon"),
            Written(.debug, "phaseChanged phase=ended")
        ]
    }
}
