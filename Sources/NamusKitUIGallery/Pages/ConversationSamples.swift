import NamusKitUI
import SwiftUI

/// The samples of the shapes, marks and text a conversation shows, and of the extensions that came with them: icon
/// tiles, symbol badges, a person's colour and timestamps that name days; and a bubble's states: deleted, a few emoji,
/// photos alone, and a translation under its words.
enum ConversationSample: String, CaseIterable {
    case bubbleOutgoingRun
    case bubbleIncoming
    case deliveryMarks
    case deliveryMarksOnMedia
    case durationText
    case durationTextRunning
    case waveformBars
    case waveformBarsLive
    case typingDots
    case captionLabel
    case captionLabelToned
    case distanceText
    case codeGroups
    case qrCode
    case qrCodeNotCopyable
    case watermark
    case personColor
    case timestampCompact
    case timestampDay
    case timestampLastSeen
    case iconTile
    case badgeSymbol
    case bubbleDeleted
    case bubbleEmoji
    case bubbleMedia
    case bubbleTranslated
}

/// One of the conversation samples, drawn with the theme above it.
struct ConversationSampleView: View {
    let sample: ConversationSample

    @Environment(\.resolvedTheme) private var theme

    // The samples' words are shown as they are, so they never reach the kit's String Catalog.
    private static let message = "See you at six"
    private static let author = "Ada Lovelace"
    /// Monday, 30 November 2026, 00:53 UTC: a fixed moment, so the dated samples draw the same each time.
    private static let moment = Date(timeIntervalSince1970: 1_796_000_000)
    private static let levels = (0..<48).map { abs(sin(Double($0) / 3)) }
    private static let sampleWidth: CGFloat = 220
    private static let codeSide: CGFloat = 120

    var body: some View {
        switch sample {
        case .bubbleOutgoingRun:
            VStack(alignment: .trailing, spacing: theme.spacing.xxSmall) {
                ForEach([RunPosition.first, .middle, .last], id: \.self) { run in
                    bubble(side: .trailing, run: run, role: .outgoingBubble)
                }
            }
        case .bubbleIncoming:
            bubble(side: .leading, run: .alone, role: .incomingBubble)
        case .deliveryMarks:
            HStack(spacing: theme.spacing.small) {
                ForEach(DeliveryStatus.allCases, id: \.self) { status in
                    DeliveryMark(status)
                }
            }
            .padding(theme.spacing.small)
            .surface(.outgoingBubble)
        case .deliveryMarksOnMedia:
            HStack(spacing: theme.spacing.small) {
                ForEach(DeliveryStatus.allCases, id: \.self) { status in
                    DeliveryMark(status, onMedia: true)
                }
            }
            .padding(theme.spacing.small)
            .surface(.overlayOnMedia)
        case .durationText:
            DurationText(.seconds(272))
        case .durationTextRunning:
            DurationText(since: Self.moment, pausedAt: Self.moment.addingTimeInterval(3_660))
        case .waveformBars:
            WaveformBars(levels: Self.levels, progress: 0.4)
                .frame(width: Self.sampleWidth)
        case .waveformBarsLive:
            WaveformBars(liveLevels: Array(Self.levels.prefix(20)))
                .frame(width: Self.sampleWidth)
        case .typingDots:
            TypingDots()
                .padding(theme.spacing.medium)
                .surface(.incomingBubble, in: BubbleShape(side: .leading, run: .alone, in: theme))
        case .captionLabel:
            Label(String("Forwarded"), systemImage: "arrowshape.turn.up.forward")
                .labelStyle(.caption)
        case .captionLabelToned:
            Label(String("Verified purchase"), systemImage: "checkmark.seal")
                .labelStyle(.caption(tone: .success))
        case .distanceText:
            VStack(alignment: .leading) {
                DistanceText(Measurement(value: 3.8, unit: .kilometers))
                DistanceText(Measurement(value: 0.2, unit: .kilometers))
            }
        case .codeGroups:
            CodeGroupsText("052171390645231098765432109876543210987654321098765432101234")
                .frame(width: Self.sampleWidth)
        case .qrCode:
            QRCodeImage("https://example.com/invite/abc123", label: String("Your code"))
                .frame(width: Self.codeSide)
        case .qrCodeNotCopyable:
            // A code whose string people shouldn't paste elsewhere: it offers no Copy action.
            QRCodeImage("https://example.com/pair/7f3a9c", label: String("Pairing code"))
                .qrCodeCopyable(false)
                .frame(width: Self.codeSide)
        case .watermark:
            Color.clear
                .frame(width: Self.codeSide, height: Self.codeSide)
                .surface(.card)
                .watermark("member-4821")
        case .personColor:
            Text(verbatim: Self.author)
                .textStyle(.subheadline)
                .foregroundStyle(theme.personColor(seed: Self.author, on: .incomingBubble))
                .padding(theme.spacing.small)
                .surface(.incomingBubble)
        case .timestampCompact:
            TimestampText(Self.moment, style: .compact)
        case .timestampDay:
            TimestampText(Self.moment, style: .day)
        case .timestampLastSeen:
            TimestampText(Self.moment, style: .lastSeen)
        case .iconTile:
            HStack(spacing: theme.spacing.small) {
                IconTile(Icon(systemImage: "wifi"), fill: .accent)
                IconTile(Icon(systemImage: "bell.badge.fill"), fill: .danger, in: .circle)
            }
        case .badgeSymbol:
            HStack(spacing: theme.spacing.small) {
                Badge(String("Mentioned"), systemImage: "at")
                Badge(systemImage: "crown.fill", tone: .warning)
            }
        case .bubbleDeleted:
            Bubble.deleted(side: .leading, run: .first, date: Self.moment, sender: Self.sender)
                .frame(width: Self.bubbleWidth)
        case .bubbleEmoji:
            Bubble(side: .trailing, date: Self.moment, status: .read, style: .emoji) {
                Text(verbatim: "🎉🙌")
            }
            .frame(width: Self.bubbleWidth)
        case .bubbleMedia:
            VStack(spacing: theme.spacing.xSmall) {
                Bubble(side: .leading, date: Self.moment, style: .media) {
                    Self.photo
                }
                Bubble(side: .trailing, date: Self.moment, status: .delivered, style: .media, forwarding: .once) {
                    Self.photo
                }
            }
            .frame(width: Self.bubbleWidth)
        case .bubbleTranslated:
            Bubble(
                side: .leading,
                run: .first,
                date: Self.moment,
                sender: Self.sender,
                footer: Text(verbatim: "Nos vemos a las seis"),
                onReply: {},
                content: { Text(verbatim: Self.message) }
            )
            .frame(width: Self.bubbleWidth)
        }
    }

    /// How wide the bubbles' samples are: a phone's conversation.
    private static let bubbleWidth: CGFloat = 320
    /// Ada, who wrote the deleted and the translated items.
    private static let sender = BubbleSender(Text(verbatim: author), colorSeed: author)

    /// A photo in a bubble, as the kit's placeholder draws it where the app sets no loader.
    private static var photo: some View {
        MediaThumbnail(ImageReference(id: "sample-photo")) {}
            .frame(width: sampleWidth)
    }

    /// A message in a bubble on `side`, at `run`'s place in its run, on `role`'s surface.
    private func bubble(side: HorizontalEdge, run: RunPosition, role: SurfaceRole) -> some View {
        let shape = BubbleShape(side: side, run: run, in: theme)
        return Text(verbatim: Self.message)
            .padding(theme.spacing.small)
            .padding(side == .leading ? .leading : .trailing, shape.tailWidth)
            .surface(role, in: shape)
    }
}
