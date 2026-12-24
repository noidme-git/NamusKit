import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension LogCoverageTests {
    /// What one of the conversation samples writes, as ``duty(of:)`` asks; the gallery draws these samples with
    /// `ChatSampleView`.
    static func chatDuty(of sample: ChatSample) -> Duty { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .timestampLine, .timestampLineFlagged, .timestampLineOnMedia, .timestampLineRightToLeft:
            .silent(.timestampLine)
        case .inlineNotice, .inlineNoticeBand, .inlineNoticeDay, .inlineNoticeAction:
            .writes(.inlineNotice)
        case .typingIndicator, .typingIndicatorGroup:
            .writes(.typingIndicator)
        case .reactionStrip, .reactionStripOverflow:
            .writes(.reactionStrip)
        case .reactionPicker, .reactionPickerChosen:
            .writes(.reactionPicker)
        case .voiceClipPlayer, .voiceClipPlayerPlaying, .voiceClipPlayerFailed, .voiceClipPlayerLive,
             .voiceClipPlayerLoading, .voiceClipPlayerPaused, .voiceClipPlayerEnded:
            .writes(.voiceClipPlayer)
        case .transferOverlay, .transferOverlayUpload, .transferOverlayMoving, .transferOverlayFailed,
             .transferOverlayCancelled:
            .writes(.transferOverlay)
        case .sendButton, .sendButtonRecord, .sendButtonSave, .sendButtonDisabled:
            .writes(.sendButton)
        case .jumpButton, .jumpButtonCount:
            .writes(.jumpButton)
        case .quoteBlock, .quoteBlockPhoto, .quoteBlockUnavailable:
            .writes(.quoteBlock)
        case .linkCard, .linkCardCompact:
            .writes(.linkCard)
        case .threadRow, .threadRowQuiet, .threadRowSubject:
            .writes(.threadRow)
        case .quoteBar, .quoteBarEdit:
            .writes(.quoteBar)
        case .personTitle, .personTitleComposing, .personTitleMarks:
            .writes(.personTitle)
        case .recordingBar, .recordingBarPaused:
            .writes(.recordingBar)
        case .composer, .composerReadOnly:
            .writes(.composer)
        case .bubble, .bubbleFailed:
            .writes(.bubble)
        case .previewMenu:
            .writes(.previewMenu)
        case .offerCard, .offerCardFromYou, .offerCardCountered, .offerCardAccepted, .offerCardDeclined,
             .offerCardWithdrawn, .offerCardExpired, .offerCardInBubble:
            .writes(.offerCard)
        case .offerEntry:
            .writes(.offerEntry)
        }
    }

    /// What one of the call samples writes, as ``duty(of:)`` asks; the gallery draws these samples with
    /// `CallSampleView`.
    static func callDuty(of sample: CallSample) -> Duty {
        switch sample {
        case .actionTiles, .actionTilesToggled, .actionTileSquare, .actionTilePlain, .actionTileBadged,
             .actionTileProgress, .actionTileDisabled, .actionTileImage:
            .writes(.actionTile)
        case .callHeaderRinging, .callHeaderConnected, .callHeaderEnded:
            .silent(.callHeader)
        case .callRowMissed, .callRowOutgoing, .callRowRepeated:
            .writes(.callRow)
        case .participantTile, .participantTileVideoOff:
            .silent(.participantTile)
        case .callControls, .callControlsRinging, .callControlsOverVideo:
            .writes(.callControls)
        case .participantGridOneToOne, .participantGrid, .participantGridFocused:
            .writes(.participantGrid)
        }
    }

    /// Draws ``CallControls`` over a video as they hide and show again, then taps a control, turns a toggle and
    /// chooses where the sound goes through the seams their tiles call, and returns what they write.
    static func driveCallControls(_ log: Log) -> [Written] {
        let outputs = [
            CallControls.AudioOutput(id: appText, title: Text(verbatim: appText), systemImage: appText),
            CallControls.AudioOutput(id: "other", title: Text(verbatim: appText), systemImage: appText, isChosen: true)
        ]
        func controls(isShown: Bool) -> some View {
            CallControls(
                [.init(.mute), .init(.speaker), .init(.end)],
                audioOutputs: outputs,
                backdrop: .media,
                isShown: .constant(isShown)
            ) { _ in }
            .log(log)
        }
        let stage = Stage(controls(isShown: true))
        stage.show(controls(isShown: false))
        stage.show(controls(isShown: true))
        let events = CallControlsEvents(log: log)
        CallControls.tap(.end, events: events) { _ in }
        CallControls.toggle(.mute, to: true, events: events) { _ in }
        CallControls.choose(appText, in: outputs, events: events) { _ in }
        return [
            Written(.debug, "hidden"),
            Written(.debug, "shown"),
            Written(.info, "tapped control=end"),
            Written(.info, "toggled control=mute isOn=true"),
            Written(.info, "audioOutputChosen index=0")
        ]
    }

    /// Draws a ``ParticipantGrid`` one to one, moves your tile to another corner, lays out more people, then shows a
    /// person large and everyone again through the seam its tiles call, and returns what it writes.
    static func driveParticipantGrid(_ log: Log) -> [Written] {
        struct Person: Identifiable {
            let id: String
        }
        let others = [Person(id: appText), Person(id: appText + "2"), Person(id: appText + "3")]
        func grid(_ count: Int, corner: ScreenCorner) -> some View {
            ParticipantGrid(
                Array(others.prefix(count)),
                you: Person(id: appText + "you"),
                focused: .constant(nil),
                yourCorner: .constant(corner)
            ) {
                ParticipantTile($0.id)
            }
            .log(log)
        }
        let stage = Stage(grid(1, corner: .bottomTrailing))
        stage.show(grid(1, corner: .topLeading))
        stage.show(grid(3, corner: .topLeading))
        let events = ParticipantGridEvents(log: log)
        let focused = HeldValue<String?>(nil)
        ParticipantGridLook.tap(appText, at: 0, focused: focused.binding, events: events)
        ParticipantGridLook.tap(appText, at: 0, focused: focused.binding, events: events)
        return [
            Written(.debug, "layout count=2 arrangement=oneToOne"),
            Written(.info, "selfMoved corner=topLeading"),
            Written(.debug, "layout count=4 arrangement=grid"),
            Written(.info, "pinned index=0"),
            Written(.info, "unpinned")
        ]
    }

    /// Draws an ``InlineNotice`` with an action, then taps it through the seam its button calls, and returns what it
    /// writes.
    static func driveInlineNotice(_ log: Log) -> [Written] {
        let action = InlineNotice.Action(appText) {}
        _ = Stage(InlineNotice(appText, systemImage: appText, action: action).log(log))
        InlineNotice.perform(action, events: InlineNoticeEvents(log: log))
        return [Written(.info, "actionTapped")]
    }

    /// Shows a ``TypingIndicator`` with words the kit can speak, then hides it, and returns what it writes.
    static func driveTypingIndicator(_ log: Log) -> [Written] {
        func indicator(isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                TypingIndicator(appText, author: appText)
            }
            .log(log)
        }
        let stage = Stage(indicator(isShown: true))
        stage.show(indicator(isShown: false))
        return [
            Written(.debug, "shown"),
            Written(.debug, "announced"),
            Written(.debug, "hidden")
        ]
    }

    /// Draws a ``ReactionStrip``, then taps a reaction through the seam its buttons call, and "+2", and returns what
    /// it writes.
    static func driveReactionStrip(_ log: Log) -> [Written] {
        let reactions = [
            ReactionSummary(.emoji(appText), count: 4),
            ReactionSummary(.symbol(systemImage: appText, title: Text(verbatim: appText)), count: 2, includesYou: true)
        ]
        _ = Stage(ReactionStrip(reactions, onTap: { _ in }, onShowAll: {}).log(log))
        let events = ReactionStripEvents(log: log)
        ReactionStrip.tap(reactions[1], at: 1, events: events) { _ in }
        events.overflowTapped()
        return [
            Written(.info, "tapped index=1 isYours=true"),
            Written(.info, "overflowTapped")
        ]
    }

    /// Draws a ``ReactionPicker``, then chooses a reaction and takes it back through the seam its buttons call, and
    /// returns what it writes.
    static func driveReactionPicker(_ log: Log) -> [Written] {
        let choices: [ReactionSummary.Content] = [.emoji(appText), .emoji("👍"), .emoji("😂")]
        let selection = HeldValue<ReactionSummary.Content?>(nil)
        _ = Stage(ReactionPicker(choices, selection: selection.binding) {}.log(log))
        let events = ReactionPickerEvents(log: log)
        ReactionPicker.choose(choices[2], at: 2, in: selection.binding, events: events)
        ReactionPicker.choose(choices[2], at: 2, in: selection.binding, events: events)
        events.moreTapped()
        return [
            Written(.info, "chosen index=2"),
            Written(.info, "removed"),
            Written(.info, "moreTapped")
        ]
    }

    /// Draws a preview menu's layer as it lies over the screen, under Reduce Motion so it shows at once, closes it by
    /// VoiceOver's escape, then chooses its second action through the step its buttons take, and returns what it
    /// writes. Its reactions are a ``ReactionPicker``, which writes its own.
    static func drivePreviewMenu(_ log: Log) -> [Written] {
        let actions = [
            MenuAction(id: "copy", appText) {},
            MenuAction(id: "delete", appText, role: .destructive) {}
        ]
        let item = CGRect(x: 16, y: 300, width: 240, height: 60)
        let layer = PreviewMenuLayer(
            held: PreviewMenuLook.Held(view: item, item: item),
            placesOverItem: true,
            actions: actions,
            reactions: nil
        ) { _ in
        } preview: {
            Text(verbatim: appText)
        }
        try? DrawnAccessibility(layer.environment(\.forcedAccessibility, .reducesMotion).log(log)).escape {
            $0 == PreviewMenuLook.accessibility
        }
        PreviewMenuLook.choose("delete", in: actions, events: PreviewMenuEvents(log: log))()
        return [
            Written(.notice, "shown"),
            Written(.notice, "dismissed reason=escape"),
            Written(.info, "actionChosen index=1")
        ]
    }

    /// Draws a ``VoiceClipPlayer`` as its clip loads and fails, then plays, seeks and changes its speed through the
    /// seams its buttons and gestures call, and returns what it writes.
    static func driveVoiceClipPlayer(_ log: Log) -> [Written] {
        func player(_ state: PlaybackState) -> some View {
            VoiceClipPlayer(
                levels: [0.2, 0.8, 0.5],
                duration: .seconds(42),
                state: state,
                position: .constant(.zero),
                rate: .constant(1),
                isPlayed: false,
                speaker: Avatar(appText),
                onPlay: {},
                onPause: {}
            )
            .log(log)
        }
        let stage = Stage(player(.idle))
        stage.show(player(.loading))
        stage.show(player(.failed))
        let events = VoiceClipPlayerEvents(log: log)
        VoiceClipPlayer.play(state: .failed, source: .tap, events: events) {}
        VoiceClipPlayer.play(state: .paused, source: .accessibility, events: events) {}
        VoiceClipPlayer.seek(HeldValue(Duration.zero).binding, to: 30, events: events)
        VoiceClipPlayer.changeRate(HeldValue(1.0).binding, among: [1, 1.5, 2], events: events)
        return [
            Written(.debug, "stateChanged state=loading"),
            Written(.debug, "stateChanged state=failed"),
            Written(.warning, "loadFailed"),
            Written(.info, "retryTapped source=tap"),
            Written(.info, "playTapped source=accessibility"),
            Written(.info, "seeked to=underOneMinute"),
            Written(.info, "rateChanged rate=150")
        ]
    }

    /// Draws a ``TransferOverlay`` as its photo arrives, then taps download and cancel through the seam its button
    /// calls, and returns what it writes.
    static func driveTransferOverlay(_ log: Log) -> [Written] {
        func overlay(_ state: TransferState) -> some View {
            TransferOverlay(state, onStart: {}, onCancel: {}, onRetry: {}).log(log)
        }
        let stage = Stage(overlay(.notStarted(byteCount: 1_000)))
        stage.show(overlay(.transferring(progress: 0.1)))
        stage.show(overlay(.transferring(progress: 0.2)))
        stage.show(overlay(.transferring(progress: 0.6)))
        stage.show(overlay(.complete))
        let events = TransferOverlayEvents(log: log)
        TransferOverlay.perform(.start, direction: .download, events: events) { _ in }
        TransferOverlay.perform(.cancel, direction: .upload, events: events) { _ in }
        return [
            Written(.debug, "stateChanged state=transferring quarter=0"),
            Written(.debug, "stateChanged state=transferring quarter=2"),
            Written(.debug, "stateChanged state=complete"),
            Written(.info, "downloadTapped"),
            Written(.info, "cancelTapped")
        ]
    }

    /// Draws a ``SendButton``, then sends, schedules, and records through its gesture's rules and the seam its
    /// gesture and actions call, and returns what it writes.
    static func driveSendButton(_ log: Log) -> [Written] {
        _ = Stage(SendButton(mode: .record, onSend: {}, onSchedule: {}).log(log))
        let events = SendButtonEvents(log: log)
        let start = AccessibilityCoverageTests.moment
        var gesture = SendButtonGesture()
        var outputs = gesture.pressed(at: start, mode: .record)
        outputs += gesture.released(at: start.addingTimeInterval(0.2), mode: .record, canSchedule: true)
        outputs += gesture.pressed(at: start, mode: .record)
        outputs += gesture.moved(by: CGSize(width: 0, height: -200), layoutDirection: .leftToRight)
        outputs += gesture.released(at: start.addingTimeInterval(1), mode: .record, canSchedule: true)
        outputs += gesture.pressed(at: start.addingTimeInterval(5), mode: .record)
        outputs += gesture.released(at: start.addingTimeInterval(5.1), mode: .record, canSchedule: true)
        outputs += gesture.pressed(at: start, mode: .send)
        outputs += gesture.released(at: start.addingTimeInterval(1), mode: .send, canSchedule: true)
        outputs += gesture.pressed(at: start, mode: .send)
        outputs += gesture.released(at: start.addingTimeInterval(0.1), isInside: false, mode: .send, canSchedule: true)
        outputs += gesture.pressed(at: start, mode: .record)
        outputs += gesture.touchCancelled()
        for output in outputs {
            SendButton.perform(output, source: .gesture, events: events) { _ in }
        }
        SendButton.perform(.save, source: .accessibilityAction, events: events) { _ in }
        SendButton.perform(.recordStarted, source: .accessibilityAction, events: events) { _ in }
        SendButton.perform(.recordCancelled(.dismissed), source: .accessibilityAction, events: events) { _ in }
        return [
            Written(.info, "recordStarted source=gesture"),
            Written(.warning, "tooShort"),
            Written(.info, "recordCancelled reason=tooShort"),
            Written(.info, "recordStarted source=gesture"),
            Written(.info, "recordLocked"),
            Written(.info, "recordSent"),
            Written(.info, "scheduleRequested"),
            Written(.debug, "pressAbandoned"),
            Written(.info, "recordStarted source=gesture"),
            Written(.warning, "touchCancelled"),
            Written(.info, "recordCancelled reason=system"),
            Written(.info, "saveTapped"),
            Written(.info, "recordStarted source=accessibilityAction"),
            Written(.info, "recordCancelled reason=dismissed")
        ]
    }

    /// Draws a ``JumpButton`` with new items, then taps it through the seam its button calls, and returns what it
    /// writes.
    static func driveJumpButton(_ log: Log) -> [Written] {
        _ = Stage(JumpButton(newCount: 3) {}.log(log))
        JumpButton.tap(newCount: 3, events: JumpButtonEvents(log: log)) {}
        JumpButton.tap(newCount: 0, events: JumpButtonEvents(log: log)) {}
        return [
            Written(.info, "tapped hadNew=true"),
            Written(.info, "tapped hadNew=false")
        ]
    }

    /// Draws a toggle ``ActionTile`` the app turns on, then taps a tile and the toggle through the seams their
    /// buttons call, and returns what it writes.
    static func driveActionTile(_ log: Log) -> [Written] {
        func tile(isOn: Bool) -> some View {
            ActionTile(Text(verbatim: appText), systemImage: appText, isOn: .constant(isOn)).log(log)
        }
        let stage = Stage(tile(isOn: false))
        stage.show(tile(isOn: true))
        ActionTile.tap(events: ActionTileEvents(log: log)) {}
        ToggleEvents(log: log, category: ActionTileEvents.category).toggle(.constant(true))
        return [
            Written(.debug, "changed isOn=true"),
            Written(.info, "tapped"),
            Written(.info, "toggled isOn=false")
        ]
    }

    /// Draws a ``CallRow``, then calls back and asks for Info through the seams its buttons call, and returns what it
    /// writes.
    static func driveCallRow(_ log: Log) -> [Written] {
        let call = CallSummary(
            id: appText,
            name: appText,
            direction: .incoming,
            outcome: .missed,
            date: AccessibilityCoverageTests.moment
        )
        _ = Stage(CallRow(call, onCall: {}, onInfo: {}).log(log))
        let events = CallRowEvents(log: log)
        CallRow.call(call, events: events) {}
        CallRow.showInfo(events: events) {}
        return [
            Written(.info, "tapped id=<redacted>"),
            Written(.info, "infoTapped")
        ]
    }
}
