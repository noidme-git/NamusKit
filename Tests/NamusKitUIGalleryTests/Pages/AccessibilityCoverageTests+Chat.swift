import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension AccessibilityCoverageTests {
    // swiftlint:disable cyclomatic_complexity function_body_length
    /// What VoiceOver gets from one of the conversation samples.
    static func chatReading(of sample: ChatSample) -> Reading {
        switch sample {
        case .timestampLine, .timestampLineFlagged, .timestampLineOnMedia, .timestampLineRightToLeft:
            .element(TimestampLineLook.accessibility)
        case .inlineNotice, .inlineNoticeBand, .inlineNoticeAction:
            .element(InlineNoticeLook.wordsAccessibility(isDay: false))
        case .inlineNoticeDay:
            .element(InlineNoticeLook.wordsAccessibility(isDay: true))
        case .typingIndicator, .typingIndicatorGroup:
            .element(TypingIndicatorLook.accessibility(label: Text(verbatim: "Ada is typing")))
        case .reactionStrip:
            .control(
                name: ReactionStripLook.accessibility(of: ReactionSummary(.emoji("👍"), count: 3, includesYou: true)),
                target: ButtonChromeLook.labelAccessibility
            )
        case .reactionStripOverflow:
            .control(
                name: ReactionStripLook.overflowAccessibility(2, isButton: true),
                target: ButtonChromeLook.labelAccessibility
            )
        case .reactionPicker:
            .control(
                name: ReactionPickerLook.accessibility(of: .emoji("👍"), isChosen: false),
                target: ButtonChromeLook.labelAccessibility
            )
        case .reactionPickerChosen:
            .control(
                name: ReactionPickerLook.accessibility(of: .emoji("❤️"), isChosen: true),
                target: ButtonChromeLook.labelAccessibility
            )
        case .voiceClipPlayer, .voiceClipPlayerFailed, .voiceClipPlayerLoading, .voiceClipPlayerPlaying,
             .voiceClipPlayerLive, .voiceClipPlayerPaused, .voiceClipPlayerEnded:
            voiceClip(sample.voiceClip)
        case .transferOverlay, .transferOverlayUpload:
            transfer(.notStarted(byteCount: 2_400_000), direction: sample == .transferOverlay ? .download : .upload)
        case .transferOverlayCancelled:
            transfer(.cancelled, direction: .download)
        case .transferOverlayMoving:
            transfer(.transferring(progress: 0.4), direction: .download)
        case .transferOverlayFailed:
            transfer(.failed, direction: .upload)
        case .sendButton, .sendButtonDisabled, .sendButtonRecord, .sendButtonSave:
            sendButton(sample == .sendButtonRecord ? .record : sample == .sendButtonSave ? .save : .send)
        case .jumpButton:
            .control(name: JumpButtonLook.accessibility(newCount: 0), target: ButtonChromeLook.labelAccessibility)
        case .jumpButtonCount:
            .control(name: JumpButtonLook.accessibility(newCount: 3), target: ButtonChromeLook.labelAccessibility)
        case .quoteBlock, .quoteBlockPhoto, .quoteBlockUnavailable: quoteReading(sample.quote)
        case .linkCard, .linkCardCompact: linkCardReading
        case .threadRow:
            .element(ThreadRowLook.mentionAccessibility)
        case .threadRowQuiet:
            .element(ThreadRowLook.mutedAccessibility)
        case .threadRowSubject:
            // The item's title and price read together, after the person's name and before the last item.
            .element(ThreadRowLook.subjectAccessibility)
        case .quoteBar, .quoteBarEdit:
            // The bar's quote only shows, named for what the bar is for.
            sample.quote.map { quote in
                let relation = QuoteBarLook.relation(sample == .quoteBarEdit ? .edit : .reply, author: quote.author)
                return .element(QuoteBlockLook.accessibility(quote, relation: relation, isTappable: false))
            } ?? .addsNothing("no quote")
        case .personTitle, .personTitleComposing:
            // One button that reads the name then the line; the gallery's person is Ada Lovelace.
            .element(PersonTitleLook.accessibility(name: "Ada Lovelace", hint: nil, isTappable: true))
        case .personTitleMarks:
            // The marks after the name, said in words: the number checked, then Top rated.
            .element(NameMarksLook.accessibility([.phone], highlight: ChatSampleView.topRated))
        case .recordingBar:
            // A running time is read with the moment it's read at; its buttons read by their titles.
            .control(name: nil, target: ButtonChromeLook.labelAccessibility)
        case .recordingBarPaused:
            .element(RecordingBarLook.statusAccessibility(ChatSampleView.pausedRecording, now: .distantPast))
        case .composer:
            // The quote above the field, attach, the field named by its placeholder, and Send.
            .element(IconButton(Text(ComposerLook.attachWords), systemImage: ComposerLook.attachSymbol) {}
                .accessibility)
        case .composerReadOnly:
            .system("the app's reason is text the system reads, alone, in place of the field and its buttons")
        case .bubble:
            // Each bubble one element: the sender, "Forwarded", the quote, the words, the time and the ticks.
            .element(BubbleLook.accessibility(offersRetry: false))
        case .bubbleFailed:
            .element(BubbleLook.accessibility(offersRetry: true))
        case .previewMenu:
            // Modal: only the menu, a group with its actions as buttons, then Close for the dimmed screen.
            .element(PreviewMenuLook.accessibility)
        case .offerCard, .offerCardFromYou, .offerCardCountered, .offerCardAccepted, .offerCardDeclined,
             .offerCardWithdrawn, .offerCardExpired, .offerCardInBubble, .offerEntry:
            // A group: the words one element, then each answer a button of its own.
            .element(OfferCardLook.cardAccessibility)
        }
    }
    // swiftlint:enable cyclomatic_complexity function_body_length

    /// What VoiceOver gets from a quote sample: whatever it quotes, who is quoted and then what, as a button that
    /// jumps to it.
    static func quoteReading(_ quote: QuoteSummary?) -> Reading {
        .control(
            name: QuoteBlockLook.accessibility(
                quote ?? QuoteSummary(author: Text(verbatim: ""), colorSeed: "", content: .unavailable),
                isTappable: true
            ),
            target: ButtonChromeLook.labelAccessibility
        )
    }

    /// What VoiceOver gets from a link preview sample: one link, its title, then the host it goes to.
    static var linkCardReading: Reading {
        .control(
            name: LinkCardLook.accessibility(title: Text(verbatim: "A guide"), host: "example.com"),
            target: ButtonChromeLook.labelAccessibility
        )
    }

    /// What VoiceOver gets from one of the call samples.
    static func callReading(of sample: CallSample) -> Reading { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .actionTiles, .actionTileSquare, .actionTilePlain, .actionTileImage:
            actionTile(isToggle: false, isOn: false)
        case .actionTilesToggled:
            actionTile(isToggle: true, isOn: true)
        case .actionTileDisabled:
            actionTile(isToggle: true, isOn: false)
        case .actionTileBadged:
            actionTile(isToggle: false, isOn: false, badgeCount: 3)
        case .actionTileProgress:
            actionTile(isToggle: false, isOn: false, progress: 0.4)
        case .callHeaderRinging, .callHeaderConnected, .callHeaderEnded:
            .element(CallHeaderLook.nameAccessibility)
        case .callRowMissed, .callRowOutgoing, .callRowRepeated:
            .control(name: CallRowLook.accessibility, target: ButtonChromeLook.labelAccessibility)
        case .participantTile:
            .element(ParticipantTileLook.accessibility(
                name: "Ada Lovelace",
                state: ParticipantTileLook.State(video: .on, isSpeaking: true, isPinned: true)
            ))
        case .participantTileVideoOff:
            .element(ParticipantTileLook.accessibility(
                name: "Ada Lovelace",
                state: ParticipantTileLook.State(video: .off, isMuted: true)
            ))
        case .callControls:
            actionTile(isToggle: true, isOn: true)
        case .callControlsRinging:
            actionTile(isToggle: false, isOn: false)
        case .callControlsOverVideo:
            .control(
                name: ActionTileLook.choiceAccessibility(chosen: Text(verbatim: "Headphones")),
                target: ButtonChromeLook.labelAccessibility
            )
        case .participantGridOneToOne:
            // One to one, no tile takes a tap; your own tile in its corner offers its moves to the other corners.
            .gesture(CornerSnap.accessibility(resting: .bottomTrailing, allowed: .all, layoutDirection: .leftToRight))
        case .participantGrid:
            .gesture(ParticipantGridLook.tileAccessibility(isFocused: false))
        case .participantGridFocused:
            .gesture(ParticipantGridLook.tileAccessibility(isFocused: true))
        }
    }

    /// The voice message `clip` describes, as the gallery draws it: the adjustable element, and the waveform inside it
    /// that takes the touches.
    private static func voiceClip(_ clip: VoiceClipSample?) -> Reading {
        guard let clip else { return .addsNothing("not a voice message") }
        return .control(
            name: VoiceClipPlayerLook.accessibility(
                duration: VoiceClipSample.duration,
                position: clip.position,
                state: clip.state,
                isPlayed: clip.isPlayed,
                isLive: clip.isLive
            ),
            target: PositionInputLook.target
        )
    }

    /// A transfer overlay for `state` going `direction`: its one element, and the button inside it.
    private static func transfer(_ state: TransferState, direction: TransferOverlay.Direction) -> Reading {
        .control(
            name: TransferOverlayLook(state: state, direction: direction).accessibility,
            target: ButtonChromeLook.labelAccessibility
        )
    }

    /// A send button in `mode`, untouched, with no sending later.
    private static func sendButton(_ mode: SendButton.Mode) -> Reading {
        .control(
            name: SendButtonLook(mode: mode, phase: .idle, tone: .accent).accessibility(canSchedule: false),
            target: ButtonChromeLook.labelAccessibility
        )
    }

    /// An action tile: its button's or toggle's words, and its label, which takes the taps.
    private static func actionTile(
        isToggle: Bool,
        isOn: Bool,
        badgeCount: Int = 0,
        progress: Double? = nil
    ) -> Reading {
        .control(
            name: ActionTileLook.accessibility(
                isToggle: isToggle,
                isOn: isOn,
                badgeCount: badgeCount,
                progress: progress
            ),
            target: ButtonChromeLook.labelAccessibility
        )
    }
}
