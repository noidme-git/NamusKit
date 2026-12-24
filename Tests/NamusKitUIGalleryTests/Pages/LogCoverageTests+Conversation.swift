import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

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
        case .qrCode, .qrCodeNotCopyable:
            .writes(.qrCode)
        case .watermark:
            .silent(.watermark)
        case .personColor:
            .silent(.personColor)
        case .timestampCompact, .timestampDay, .timestampLastSeen:
            .silent(.timestampText)
        case .iconTile:
            .silent(.iconTile)
        case .badgeSymbol:
            .silent(.badge)
        case .bubbleDeleted, .bubbleEmoji, .bubbleMedia, .bubbleTranslated:
            .writes(.bubble)
        }
    }
    // swiftlint:enable cyclomatic_complexity

    /// Runs a ``QRCodeImage``'s drawing outcomes through the events its task writes: a code drawn, one too long, and
    /// one Core Image couldn't draw, each from the app's words, which never reach the log; then someone copying it.
    static func driveQRCode(_ log: Log) -> [Written] {
        let events = QRCodeEvents(log: log)
        events.drawn(QRCodeRendering.draw(appText))
        events.drawn(QRCodeRendering.draw(String(repeating: appText, count: 300)))
        events.drawn(.failed)
        events.copied()
        return [
            Written(.debug, "drawn"),
            Written(.warning, "tooLong"),
            Written(.error, "drawFailed"),
            Written(.info, "copied")
        ]
    }

    /// Shows a ``Bubble`` that failed to send, with a quote, then tries again, opens the quote and replies by the swipe
    /// and by name through the seams they call, and returns what it writes.
    static func driveBubble(_ log: Log) -> [Written] {
        let quote = QuoteSummary(author: Text(verbatim: appText), colorSeed: appText, content: .unavailable)
        let retry = {}
        _ = Stage(
            Bubble(side: .trailing, run: .first, date: .distantPast, status: .failed, quote: quote, onRetry: retry) {
                Text(verbatim: appText)
            }
            .frame(width: 360)
            .log(log)
        )
        let events = BubbleEvents(log: log)
        BubbleLook.retry(events: events) {}
        BubbleLook.quoteTapped(events: events) {}
        BubbleLook.reply(source: .gesture, events: events) {}
        BubbleLook.reply(source: .accessibilityAction, events: events) {}
        return [
            Written(.debug, "appeared side=trailing run=first"),
            Written(.info, "retryTapped"),
            Written(.info, "quoteTapped"),
            Written(.info, "replied source=gesture"),
            Written(.info, "replied source=accessibilityAction")
        ]
    }
}

extension LogCoverageTests.SilentComponent {
    /// Why a conversation component writes nothing; empty for any other, which the reasons test catches.
    var conversationReason: String {
        switch self {
        case .bubbleShape:
            "BubbleShape only outlines a bubble; the bubble that holds it writes what people do with it."
        case .deliveryMark:
            "DeliveryMark only draws the status it's given; the code that delivers messages logs their delivery."
        case .durationText:
            "DurationText only formats a length or counts a time; a length is never logged."
        case .waveformBars:
            "WaveformBars only draws the levels and progress it's given; the player writes playback."
        case .typingDots:
            "TypingDots only animates; the view around it says, and the app logs, who is typing."
        case .captionLabelStyle:
            "CaptionLabelStyle only draws a label's icon and words; the app's words are never logged."
        case .distanceText:
            "DistanceText only words the distance it's given; a distance is never logged."
        case .codeGroupsText:
            "CodeGroupsText only lays out the code it's given; a code is never logged."
        case .watermark:
            "watermark(_:) only draws the mark it's given; its text is never logged."
        case .personColor:
            "A person's colour is a value the theme works out; the view that draws a name writes nothing for it."
        default:
            ""
        }
    }
}

extension LogCoverageTests {
    /// Draws the other side's open ``OfferCard``, then accepts and counters it through the seam its answers call, and
    /// returns what it writes: the state as it shows, then each answer by its step, never the amount.
    static func driveOfferCard(_ log: Log) -> [Written] {
        let offer = OfferSummary(
            id: appText,
            step: .make,
            price: Price(amount: 4_500, currencyCode: "INR"),
            state: .open,
            isFromYou: false,
            subject: Text(verbatim: appText)
        )
        _ = Stage(OfferCard(offer) { _ in }.frame(width: 300).log(log))
        let events = OfferCardEvents(log: log)
        OfferCardLook.respond(.accept, events: events) { _ in }
        OfferCardLook.respond(.counter, events: events) { _ in }
        return [
            Written(.debug, "shown state=open isFromYou=false"),
            Written(.info, "answered step=accept"),
            Written(.info, "answered step=counter")
        ]
    }

    /// Draws the sheet for a counteroffer, sends it empty through the seam its Send calls, then closes it with
    /// VoiceOver's escape and takes it away, and returns what it writes: the step as it shows, the Send, the amount
    /// refused, and how it closed, never the amount.
    static func driveOfferEntry(_ log: Log) -> [Written] {
        func shown(_ isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                OfferEntrySheet(step: .counter, currencyCode: "INR", suggested: 4_500, close: {}, onSend: { _ in })
                    .frame(width: 390, height: 640)
                    .log(log)
            }
        }
        let drawn = DrawnAccessibility(shown(true))
        _ = OfferEntryLook.check(nil, events: OfferEntryEvents(log: log))
        try? drawn.escape()
        drawn.show(shown(false))
        return [
            Written(.notice, "shown step=counter"),
            Written(.info, "sendTapped"),
            Written(.warning, "refused reason=missing"),
            Written(.info, "closed source=escape")
        ]
    }
}
