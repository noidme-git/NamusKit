import NamusKitUI
import SwiftUI

/// The samples of the components a conversation is made of: a message's time and status, the notices between messages,
/// someone typing, reactions, a voice message, a photo's transfer, the composer's button, the way back to the newest
/// message, a quote of an earlier one and a link's preview; a conversation's row in a list of them, one about an item
/// for sale too; the bar above the composer for a reply or an edit; the title of a conversation with one person, with
/// their marks; the bar of a voice recording; the composer itself; a message's bubble; and an offer's card in each of
/// its states, alone, in a bubble, and answered with the sheet for another amount; and a message held open with its
/// menu.
enum ChatSample: String, CaseIterable {
    case timestampLine
    case timestampLineFlagged
    case timestampLineOnMedia
    case timestampLineRightToLeft
    case inlineNotice
    case inlineNoticeBand
    case inlineNoticeDay
    case inlineNoticeAction
    case typingIndicator
    case typingIndicatorGroup
    case reactionStrip
    case reactionStripOverflow
    case reactionPicker
    case reactionPickerChosen
    case voiceClipPlayer
    case voiceClipPlayerPlaying
    case voiceClipPlayerFailed
    case voiceClipPlayerLive
    case voiceClipPlayerLoading
    case voiceClipPlayerPaused
    case voiceClipPlayerEnded
    case transferOverlay
    case transferOverlayUpload
    case transferOverlayMoving
    case transferOverlayFailed
    case transferOverlayCancelled
    case sendButton
    case sendButtonRecord
    case sendButtonSave
    case sendButtonDisabled
    case jumpButton
    case jumpButtonCount
    case quoteBlock
    case quoteBlockPhoto
    case quoteBlockUnavailable
    case linkCard
    case linkCardCompact
    case threadRow
    case threadRowQuiet
    case threadRowSubject
    case quoteBar
    case quoteBarEdit
    case personTitle
    case personTitleComposing
    case personTitleMarks
    case recordingBar
    case recordingBarPaused
    case composer
    case composerReadOnly
    case bubble
    case bubbleFailed
    case previewMenu
    case offerCard
    case offerCardFromYou
    case offerCardCountered
    case offerCardAccepted
    case offerCardDeclined
    case offerCardWithdrawn
    case offerCardExpired
    case offerCardInBubble
    case offerEntry
}

/// One of the conversation samples, drawn with the theme above it.
struct ChatSampleView: View {
    let sample: ChatSample

    @Environment(\.resolvedTheme) private var theme

    // The samples' words are shown as they are, so they never reach the kit's String Catalog.
    static let author = "Ada Lovelace"
    /// Monday, 30 November 2026, 00:53 UTC: a fixed moment, so the dated samples draw the same each time.
    static let moment = Date(timeIntervalSince1970: 1_796_000_000)
    private static let levels = (0..<48).map { abs(sin(Double($0) / 3)) }
    static let width: CGFloat = 280

    var body: some View {
        switch sample {
        case .timestampLine:
            TimestampLine(Self.moment, status: .read)
                .padding(theme.spacing.small)
                .surface(.outgoingBubble)
        case .timestampLineFlagged:
            TimestampLine(Self.moment, status: .sent, flags: [.edited, .starred, .pinned, .disappearing, .protected])
                .padding(theme.spacing.small)
                .surface(.incomingBubble)
        case .timestampLineOnMedia:
            MediaBackdrop {
                TimestampLine(Self.moment, status: .delivered, flags: [.starred], onMedia: true)
            }
        case .timestampLineRightToLeft:
            TimestampLine(Self.moment, status: .read, flags: [.edited, .starred])
                .padding(theme.spacing.small)
                .surface(.outgoingBubble)
                .environment(\.layoutDirection, .rightToLeft)
        case .inlineNotice:
            InlineNotice(String("Messages are end-to-end encrypted"), systemImage: "lock.fill")
                .frame(width: Self.width)
        case .inlineNoticeBand:
            InlineNotice(String("3 unread messages"), style: .band)
                .frame(width: Self.width)
        case .inlineNoticeDay:
            InlineNotice(day: Self.moment)
        case .inlineNoticeAction:
            InlineNotice(
                String("Ada changed their safety number"),
                systemImage: "shield",
                action: InlineNotice.Action(String("Verify")) {}
            )
            .frame(width: Self.width)
        case .typingIndicator:
            TypingIndicator(String("Ada is typing"))
        case .typingIndicatorGroup:
            TypingIndicator(String("Ada is typing"), author: Self.author)
        case .reactionStrip:
            ReactionStrip(
                [
                    ReactionSummary(.emoji("👍"), count: 3, includesYou: true),
                    ReactionSummary(.emoji("😂"), count: 1),
                    ReactionSummary(.symbol(systemImage: "heart.fill", title: Text(verbatim: "Love")), count: 12)
                ],
                onTap: { _ in }
            )
        case .reactionStripOverflow:
            ReactionStrip(
                ["👍", "😂", "🎉", "😮", "🙏"].map { ReactionSummary(.emoji($0), count: 2) },
                onTap: { _ in },
                onShowAll: {}
            )
        case .reactionPicker:
            ReactionPicker([.emoji("👍"), .emoji("❤️"), .emoji("😂"), .emoji("😮")], selection: .constant(nil)) {}
        case .reactionPickerChosen:
            ReactionPicker([.emoji("👍"), .emoji("❤️"), .emoji("😂")], selection: .constant(.emoji("❤️"))) {}
        case .voiceClipPlayer, .voiceClipPlayerPlaying, .voiceClipPlayerFailed, .voiceClipPlayerLive:
            voiceClip(sample.voiceClip)
        case .voiceClipPlayerLoading, .voiceClipPlayerPaused, .voiceClipPlayerEnded:
            voiceClip(sample.voiceClip)
        case .transferOverlay:
            MediaBackdrop {
                TransferOverlay(.notStarted(byteCount: 2_400_000), onStart: {}, onCancel: {}, onRetry: {})
            }
        case .transferOverlayUpload:
            MediaBackdrop {
                TransferOverlay(
                    .notStarted(byteCount: 2_400_000),
                    direction: .upload,
                    onStart: {},
                    onCancel: {},
                    onRetry: {}
                )
            }
        case .transferOverlayMoving:
            MediaBackdrop {
                TransferOverlay(.transferring(progress: 0.4), onStart: {}, onCancel: {}, onRetry: {})
            }
        case .transferOverlayFailed:
            MediaBackdrop {
                TransferOverlay(.failed, direction: .upload, onStart: {}, onCancel: {}, onRetry: {})
            }
        case .transferOverlayCancelled:
            MediaBackdrop {
                TransferOverlay(.cancelled, onStart: {}, onCancel: {}, onRetry: {})
            }
        case .sendButton:
            SendButton(mode: .send) {}
        case .sendButtonRecord:
            SendButton(mode: .record) {}
        case .sendButtonSave:
            SendButton(mode: .save) {}
        case .sendButtonDisabled:
            SendButton(mode: .send) {}
                .disabled(true)
        case .jumpButton:
            JumpButton {}
        case .jumpButtonCount:
            JumpButton(newCount: 3) {}
        case .quoteBlock, .quoteBlockPhoto, .quoteBlockUnavailable:
            quote(sample.quote)
        case .linkCard:
            if let link = Self.link {
                LinkCard(link)
                    .frame(width: Self.width)
            }
        case .linkCardCompact:
            if let link = Self.link {
                LinkCard(link, style: .compact) {}
                    .frame(width: Self.width)
            }
        case .threadRow:
            ThreadRow(Self.unreadThread, actions: Set(ThreadAction.allCases)) {} perform: { _ in }
                .frame(width: 340)
        case .threadRowQuiet:
            ThreadRow(Self.quietThread, actions: Set(ThreadAction.allCases)) {} perform: { _ in }
                .frame(width: 340)
        case .threadRowSubject:
            ThreadRow(
                Self.subjectThread,
                actions: Set(ThreadAction.allCases),
                menuItems: [MenuAction(id: "report", String("Report"), systemImage: "flag") {}]
            ) {} perform: { _ in }
            .frame(width: 340)
        case .quoteBar, .quoteBarEdit:
            if let quote = sample.quote {
                QuoteBar(quote, kind: sample == .quoteBarEdit ? .edit : .reply) {}
                    .frame(width: Self.width)
            }
        case .personTitle:
            PersonTitle(Self.author, presence: .online) {}
                .frame(width: Self.width)
        case .personTitleComposing:
            PersonTitle(Self.author, presence: .composing(.text)) {}
                .frame(width: Self.width)
        case .personTitleMarks:
            PersonTitle(Self.author, verifications: [.phone], highlight: Self.topRated, presence: .online) {}
                .frame(width: Self.width)
        case .recordingBar:
            RecordingBar(phase: .locked(since: Self.moment), levels: Self.recordingLevels, onDelete: {}, onPause: {})
                .frame(width: Self.width)
        case .recordingBarPaused:
            RecordingBar(
                phase: Self.pausedRecording,
                levels: Self.recordingLevels,
                onDelete: {},
                onResume: {},
                onSend: {}
            )
            .frame(width: Self.width)
        case .composer, .composerReadOnly:
            Self.composer(isReadOnly: sample == .composerReadOnly)
        case .bubble, .bubbleFailed:
            Self.bubbles(isFailed: sample == .bubbleFailed)
        case .offerCard, .offerCardFromYou, .offerCardCountered, .offerCardAccepted, .offerCardDeclined,
             .offerCardWithdrawn, .offerCardExpired:
            if let offer = sample.offer {
                OfferCard(offer) { _ in }
                    .frame(width: Self.width)
            }
        case .previewMenu:
            Self.heldBubble
        case .offerCardInBubble:
            Bubble(side: .leading, date: Self.moment) {
                OfferCard(Self.offer(.open, isFromYou: false)) { _ in }
            }
            .frame(width: Self.width)
        case .offerEntry:
            OfferEntrySample()
                .frame(width: Self.width)
        }
    }

    /// A recording's levels, loud in the middle.
    static let recordingLevels: [Double] = [0.1, 0.3, 0.7, 0.9, 0.6, 0.4, 0.2, 0.5, 0.8, 0.3, 0.1]

    /// A recording on hold, 21 seconds long.
    static let pausedRecording = RecordingPhase.paused(length: .seconds(21))

    /// A conversation with three unread, one of them mentioning the person, with someone online.
    static let unreadThread = ThreadSummary(
        id: "thread-1",
        title: author,
        lastItem: .init(excerpt: Text(verbatim: "See you at 5"), date: moment),
        unreadCount: 3,
        mentionsYou: true,
        presence: .online
    )

    /// The mark of a person the app rates among its best, beside their name.
    static let topRated = Highlight(Text(verbatim: "Top rated"), systemImage: "star.fill")

    /// A conversation about one item for sale, its photo and price on the row, with someone online whose number was
    /// checked and who is top rated, one unread.
    static let subjectThread = ThreadSummary(
        id: "thread-3",
        title: author,
        verifications: [.phone],
        highlight: topRated,
        subject: .init(
            Text(verbatim: "Road bike, 21 gears"),
            image: ImageReference(id: "sample-photo"),
            price: Pricing(amount: 12_500, currencyCode: "INR")
        ),
        lastItem: .init(excerpt: Text(verbatim: "Is it still available?"), date: moment),
        unreadCount: 1,
        presence: .online
    )

    /// A group's conversation the person read, pinned and muted, whose last item, a photo, they sent.
    static let quietThread = ThreadSummary(
        id: "thread-2",
        title: "Family",
        isGroup: true,
        lastItem: .init(kind: .photo, author: Text(verbatim: "You"), date: moment, status: .read),
        isMuted: true,
        isPinned: true
    )

    /// `quote`, in a reply's bubble, which jumps to it.
    @ViewBuilder private func quote(_ quote: QuoteSummary?) -> some View {
        if let quote {
            QuoteBlock(quote, on: .incomingBubble) {}
                .frame(width: Self.width)
                .padding(theme.spacing.small)
                .surface(.incomingBubble)
        }
    }

    /// A preview of a guide on an example site.
    private static let link = URL(string: "https://example.com/guide").flatMap(LinkDestination.init(url:)).map {
        LinkSummary(
            destination: $0,
            title: Text(verbatim: "A guide"),
            detail: Text(verbatim: "Everything you need for your first week."),
            image: ImageReference(id: "sample-page")
        )
    }

    /// The 42-second voice message `clip` describes, in a bubble.
    @ViewBuilder private func voiceClip(_ clip: VoiceClipSample?) -> some View {
        if let clip {
            VoiceClipPlayer(
                levels: Self.levels,
                duration: VoiceClipSample.duration,
                state: clip.state,
                position: .constant(clip.position),
                rate: .constant(1),
                isPlayed: clip.isPlayed,
                isLive: clip.isLive,
                speaker: clip.hasSpeaker ? Avatar(Self.author) : nil,
                onPlay: {},
                onPause: {}
            )
            .frame(width: Self.width)
            .padding(theme.spacing.small)
            .surface(.incomingBubble)
        }
    }
}

/// What a voice message sample shows: where its player is, how far into the clip, whether the person has played it,
/// whether it's still arriving, and whether its speaker's avatar shows. The one place the gallery and the tests that
/// read it take each voice sample from.
struct VoiceClipSample: Equatable {
    /// Every voice sample's length.
    static let duration = Duration.seconds(42)

    /// Where the player is.
    let state: PlaybackState
    /// How far into the clip it is.
    var position = Duration.zero
    /// Whether the person has played it.
    let isPlayed: Bool
    /// Whether it's still arriving.
    var isLive = false
    /// Whether the speaker's avatar shows beside it.
    var hasSpeaker = false
}

extension ChatSample {
    /// The voice message this sample shows; nil for the samples of other components.
    var voiceClip: VoiceClipSample? {
        switch self {
        case .voiceClipPlayer: VoiceClipSample(state: .idle, isPlayed: false, hasSpeaker: true)
        case .voiceClipPlayerPlaying: VoiceClipSample(state: .playing, position: .seconds(12), isPlayed: true)
        case .voiceClipPlayerFailed: VoiceClipSample(state: .failed, isPlayed: false)
        case .voiceClipPlayerLive:
            VoiceClipSample(state: .playing, position: .seconds(30), isPlayed: false, isLive: true)
        case .voiceClipPlayerLoading: VoiceClipSample(state: .loading, isPlayed: false)
        case .voiceClipPlayerPaused: VoiceClipSample(state: .paused, position: .seconds(20), isPlayed: true)
        case .voiceClipPlayerEnded: VoiceClipSample(state: .ended, position: .seconds(42), isPlayed: true)
        default: nil
        }
    }

    /// The quote of Ada's this sample shows: a message, a photo, or one not on the device; nil for the samples of
    /// other components. The one place the gallery and the tests that read it take each quote from.
    var quote: QuoteSummary? {
        let content: QuoteSummary.Content
        switch self {
        case .quoteBlock, .quoteBar, .quoteBarEdit:
            content = .available(kind: .text, excerpt: Text(verbatim: "See you at the station at five"))
        case .quoteBlockPhoto: content = .available(kind: .photo, thumbnail: ImageReference(id: "sample-photo"))
        case .quoteBlockUnavailable: content = .unavailable
        default: return nil
        }
        return QuoteSummary(author: Text(verbatim: "Ada Lovelace"), colorSeed: "Ada Lovelace", content: content)
    }
}
