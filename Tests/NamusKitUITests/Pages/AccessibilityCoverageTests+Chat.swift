import SwiftUI
@testable import NamusKitUI

extension AccessibilityCoverageTests {
    // swiftlint:disable cyclomatic_complexity
    /// What VoiceOver gets from one of the conversation molecules' samples.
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
        case .voiceClipPlayer:
            voiceClip(state: .idle)
        case .voiceClipPlayerFailed:
            voiceClip(state: .failed)
        case .voiceClipPlayerLoading:
            voiceClip(state: .loading)
        case .voiceClipPlayerPlaying, .voiceClipPlayerLive, .voiceClipPlayerPaused, .voiceClipPlayerEnded:
            voiceClip(state: .playing)
        case .transferOverlay:
            transfer(.notStarted(byteCount: 2_400_000), direction: .download)
        case .transferOverlayUpload:
            transfer(.notStarted(byteCount: 2_400_000), direction: .upload)
        case .transferOverlayCancelled:
            transfer(.cancelled, direction: .download)
        case .transferOverlayMoving:
            transfer(.transferring(progress: 0.4), direction: .download)
        case .transferOverlayFailed:
            transfer(.failed, direction: .upload)
        case .sendButton, .sendButtonDisabled:
            sendButton(.send)
        case .sendButtonRecord:
            sendButton(.record)
        case .sendButtonSave:
            sendButton(.save)
        case .jumpButton:
            .control(name: JumpButtonLook.accessibility(newCount: 0), target: ButtonChromeLook.labelAccessibility)
        case .jumpButtonCount:
            .control(name: JumpButtonLook.accessibility(newCount: 3), target: ButtonChromeLook.labelAccessibility)
        }
    }
    // swiftlint:enable cyclomatic_complexity

    /// What VoiceOver gets from one of the call molecules' samples.
    static func callReading(of sample: CallSample) -> Reading {
        switch sample {
        case .actionTiles, .actionTileSquare, .actionTilePlain:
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
        }
    }

    /// A 42-second voice message in `state`: the adjustable element, and the waveform inside it that takes the
    /// touches.
    private static func voiceClip(state: PlaybackState) -> Reading {
        .control(
            name: VoiceClipPlayerLook.accessibility(duration: .seconds(42), position: .zero, state: state),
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
