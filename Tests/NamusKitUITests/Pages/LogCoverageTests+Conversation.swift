import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    // swiftlint:disable cyclomatic_complexity
    /// What one of the conversation samples writes, as ``duty(of:)`` asks; the gallery draws these samples with
    /// `ConversationSampleView`.
    static func conversationDuty(of sample: ConversationSample) -> Duty {
        switch sample {
        case .bubbleOutgoingRun, .bubbleIncoming:
            .silent(.bubbleShape)
        case .deliveryMarks, .deliveryMarksOnMedia:
            .silent(.deliveryMark)
        case .durationText, .durationTextRunning:
            .silent(.durationText)
        case .waveformBars, .waveformBarsLive:
            .silent(.waveformBars)
        case .typingDots:
            .silent(.typingDots)
        case .captionLabel, .captionLabelToned:
            .silent(.captionLabelStyle)
        case .distanceText:
            .silent(.distanceText)
        case .codeGroups:
            .silent(.codeGroupsText)
        case .qrCode:
            .writes(.qrCode)
        case .watermark:
            .silent(.watermark)
        case .personColor:
            .silent(.personColor)
        case .timestampCompact, .timestampDay, .timestampLastSeen:
            .silent(.timestampText)
        case .iconFilled:
            .silent(.icon)
        case .badgeSymbol:
            .silent(.badge)
        }
    }
    // swiftlint:enable cyclomatic_complexity

    /// Runs a ``QRCodeImage``'s drawing outcomes through the events its task writes: a code drawn, one too long, and
    /// one Core Image couldn't draw, each from the app's words, which never reach the log.
    static func driveQRCode(_ log: Log) -> [Written] {
        let events = QRCodeEvents(log: log)
        events.drawn(QRCodeRendering.draw(appText))
        events.drawn(QRCodeRendering.draw(String(repeating: appText, count: 300)))
        events.drawn(.failed)
        return [
            Written(.debug, "drawn"),
            Written(.warning, "tooLong"),
            Written(.error, "drawFailed")
        ]
    }
}
