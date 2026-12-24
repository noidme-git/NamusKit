import Foundation
import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension AccessibilityCoverageTests {
    // swiftlint:disable cyclomatic_complexity
    /// What VoiceOver gets from one of the conversation samples: each component's own value.
    static func conversationReading(of sample: ConversationSample) -> Reading {
        switch sample {
        case .bubbleOutgoingRun, .bubbleIncoming:
            .addsNothing("A bubble's shape only outlines it; the words in it read themselves")
        case .deliveryMarks, .deliveryMarksOnMedia:
            .element(DeliveryMark.accessibility(for: .read))
        case .durationText:
            .element(DurationFormat.accessibility(.length(.seconds(272)), now: moment))
        case .durationTextRunning:
            .element(DurationFormat.accessibility(
                .running(since: moment, pausedAt: moment.addingTimeInterval(3_660)),
                now: moment.addingTimeInterval(3_660)
            ))
        case .waveformBars, .waveformBarsLive:
            .hidden(WaveformBars.accessibility)
        case .typingDots:
            .hidden(TypingDots.accessibility)
        case .captionLabel, .captionLabelToned:
            .element(CaptionLabelStyle.accessibility)
        case .distanceText:
            distance()
        case .codeGroups:
            .element(CodeGroups.accessibility(of: "05217"))
        case .qrCode:
            .element(QRCodeImage.accessibility(label: Text(verbatim: "Your code"), outcome: nil, isCopyable: true))
        case .qrCodeNotCopyable:
            .element(QRCodeImage.accessibility(label: Text(verbatim: "Pairing code"), outcome: nil, isCopyable: false))
        case .watermark:
            .hidden(WatermarkLayout.accessibility)
        case .personColor:
            .addsNothing("A person's colour only colours their name, which reads itself; their name says who it is")
        case .timestampCompact:
            timestamp(.compact)
        case .timestampDay:
            timestamp(.day)
        case .timestampLastSeen:
            timestamp(.lastSeen)
        case .iconTile:
            .hidden(IconTile(Icon(systemImage: "wifi"), fill: .accent).accessibility)
        case .badgeSymbol:
            .element(Badge(Text(verbatim: "Mentioned"), systemImage: "at").accessibility)
        case .bubbleDeleted, .bubbleEmoji, .bubbleMedia:
            // Each bubble one element, its parts read in order.
            .element(BubbleLook.accessibility(offersRetry: false))
        case .bubbleTranslated:
            // One element, its parts read in order, which offers Reply by name.
            .element(BubbleLook.accessibility(offersRetry: false, offersReply: true))
        }
    }
    // swiftlint:enable cyclomatic_complexity

    /// What VoiceOver gets from the gallery's distance, 3.8 km away.
    static func distance() -> Reading {
        let india = Locale(identifier: "en_IN")
        let kilometres = Measurement(value: 1, unit: UnitLength.kilometers)
        let shown = ShownDistance(kilometres * 3.8, floor: kilometres, locale: india)
        return .element(DistanceFormat.accessibility(shown, locale: india))
    }
}
